#!/usr/bin/env ruby
# frozen_string_literal: true

# Manages App Store signing through the App Store Connect API, so the
# TestFlight workflow doesn't depend on cloud-managed signing (Apple refuses
# that for some Admin keys too).
#
#   asc_signing.rb create-cert TYPE CSR_PEM OUT_CER     # prints the certificate id
#   asc_signing.rb find-cert TYPE KEY_PEM OUT_CER       # prints "ID EXPIRES" or exits 3
#   asc_signing.rb create-profile TYPE BUNDLE_ID CERT_ID OUT_FILE  # prints the profile id
#   asc_signing.rb ensure-profile TYPE BUNDLE_ID CERT_ID OUT_FILE  # prints the profile id
#   asc_signing.rb revoke-matching KEY_PEM               # revokes certificates made from KEY_PEM
#   asc_signing.rb delete certificates|profiles ID
#
# TYPE is an App Store Connect certificateType (DISTRIBUTION,
# MAC_INSTALLER_DISTRIBUTION) or profileType (IOS_APP_STORE, MAC_APP_STORE).
#
# Two ways to sign:
# - Lasting (preferred): the signing-certificate workflow keeps one private key
#   in the SIGNING_PRIVATE_KEY secret. Builds find its certificates by public
#   key (find-cert) and reuse profiles named for them (ensure-profile), so
#   nothing is revoked per build.
# - Per run (fallback): a key made on the runner, with certificates and
#   profiles that the workflow deletes when it finishes.
# Only certificates whose public key matches a key the workflows made are
# ever revoked, so other certificates on the team are never touched.
#
# Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (an App Store Connect API
# key with the Admin role, which certificates and profiles need), and
# optionally SIGNING_NAME, the prefix for profile names (default "NextBag CI").

require 'base64'
require 'json'
require 'net/http'
require 'openssl'
require 'time'
require 'uri'

API = 'https://api.appstoreconnect.apple.com/v1'
CERTIFICATE_TYPES = %w[DISTRIBUTION MAC_INSTALLER_DISTRIBUTION].freeze
PROFILE_TYPES = %w[IOS_APP_STORE MAC_APP_STORE].freeze

def b64url(data) = Base64.urlsafe_encode64(data, padding: false)

# ES256 JWT for the App Store Connect API (valid 20 minutes, the maximum).
def token
  key = OpenSSL::PKey::EC.new(File.read(ENV.fetch('ASC_KEY_PATH')))
  now = Time.now.to_i
  header = { alg: 'ES256', kid: ENV.fetch('ASC_KEY_ID'), typ: 'JWT' }
  payload = { iss: ENV.fetch('ASC_ISSUER_ID'), iat: now, exp: now + 1200, aud: 'appstoreconnect-v1' }
  input = "#{b64url(header.to_json)}.#{b64url(payload.to_json)}"
  der = key.sign(OpenSSL::Digest.new('SHA256'), input)
  # JWS wants the raw 64-byte r||s signature, not OpenSSL's DER encoding.
  r, s = OpenSSL::ASN1.decode(der).value.map { |n| n.value.to_s(2).rjust(32, "\0") }
  "#{input}.#{b64url(r + s)}"
end

def request(method, path, body = nil)
  uri = URI("#{API}#{path}")
  req = Net::HTTP.const_get(method.capitalize).new(uri)
  req['Authorization'] = "Bearer #{token}"
  if body
    req['Content-Type'] = 'application/json'
    req.body = body.to_json
  end
  res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
  raise "#{method.upcase} #{uri.path} failed: HTTP #{res.code} #{res.body}" unless res.is_a?(Net::HTTPSuccess)

  res.body.to_s.empty? ? {} : JSON.parse(res.body)
end

def create_certificate(type, csr_pem)
  body = { data: { type: 'certificates', attributes: { certificateType: type, csrContent: csr_pem } } }
  data = request(:post, '/certificates', body).fetch('data')
  [data.fetch('id'), Base64.decode64(data.dig('attributes', 'certificateContent'))]
end

# The bundle ID resource whose identifier matches exactly (the filter also
# returns prefix matches).
def bundle_id_resource(identifier)
  query = URI.encode_www_form('filter[identifier]' => identifier, 'limit' => 200)
  match = request(:get, "/bundleIds?#{query}").fetch('data')
                                              .find { |item| item.dig('attributes', 'identifier') == identifier }
  match&.fetch('id') or raise "No App ID #{identifier} in Certificates, Identifiers & Profiles."
end

# Certificates of TYPE made from the private key in KEY_PEM, latest expiry
# first. Revoked certificates aren't listed by the API.
def matching_certificates(type, key_pem)
  key = OpenSSL::PKey.read(key_pem)
  query = URI.encode_www_form('filter[certificateType]' => type, 'limit' => 200)
  request(:get, "/certificates?#{query}").fetch('data').filter_map do |item|
    der = Base64.decode64(item.dig('attributes', 'certificateContent').to_s)
    certificate = OpenSSL::X509::Certificate.new(der)
    next unless same_rsa_key?(certificate.public_key, key)

    { id: item.fetch('id'), der: der, expires: certificate.not_after }
  rescue OpenSSL::X509::CertificateError
    nil
  end.sort_by { |certificate| -certificate[:expires].to_i }
end

def same_rsa_key?(public_key, key)
  [public_key, key].all? { |k| k.is_a?(OpenSSL::PKey::RSA) } && public_key.n == key.n && public_key.e == key.e
end

# The newest unexpired certificate of TYPE made from KEY_PEM, or nil.
def find_certificate(type, key_pem)
  matching_certificates(type, key_pem).find { |certificate| certificate[:expires] > Time.now }
end

def signing_name = ENV.fetch('SIGNING_NAME', 'NextBag CI')

# Lasting profiles are named for their certificate, so a build can find the
# one that goes with the current key.
def profile_name(type, certificate_id) = "#{signing_name} #{type} #{certificate_id}"

def profiles_named(name)
  query = URI.encode_www_form('filter[name]' => name, 'limit' => 200)
  request(:get, "/profiles?#{query}").fetch('data').select { |item| item.dig('attributes', 'name') == name }
end

def profile_bundle_identifier(profile_id)
  request(:get, "/profiles/#{profile_id}/bundleId").dig('data', 'attributes', 'identifier')
end

def create_profile(type, identifier, certificate_id,
                   name: "#{signing_name} #{type} #{Time.now.utc.strftime('%Y%m%d%H%M%S')}")
  body = {
    data: {
      type: 'profiles',
      attributes: { name: name, profileType: type },
      relationships: {
        bundleId: { data: { type: 'bundleIds', id: bundle_id_resource(identifier) } },
        certificates: { data: [{ type: 'certificates', id: certificate_id }] }
      }
    }
  }
  data = request(:post, '/profiles', body).fetch('data')
  [data.fetch('id'), Base64.decode64(data.dig('attributes', 'profileContent'))]
end

# Reuses the active profile named for the certificate, for this App ID. A
# profile that's invalid (say, after an App ID capability change) or about
# to expire is replaced.
def ensure_profile(type, identifier, certificate_id)
  name = profile_name(type, certificate_id)
  existing = profiles_named(name).select { |item| profile_bundle_identifier(item.fetch('id')) == identifier }
  usable = existing.find do |item|
    attributes = item.fetch('attributes')
    attributes['profileState'] == 'ACTIVE' &&
      Time.parse(attributes.fetch('expirationDate')) > Time.now + 86_400
  end
  return [usable.fetch('id'), Base64.decode64(usable.dig('attributes', 'profileContent'))] if usable

  existing.each { |item| request(:delete, "/profiles/#{item.fetch('id')}") }
  create_profile(type, identifier, certificate_id, name: name)
end

# Revokes every certificate made from KEY_PEM, after deleting the lasting
# profiles named for it. Returns the revoked ids.
def revoke_matching(key_pem)
  CERTIFICATE_TYPES.flat_map do |type|
    matching_certificates(type, key_pem).map do |certificate|
      id = certificate[:id]
      PROFILE_TYPES.each do |profile_type|
        profiles_named(profile_name(profile_type, id)).each { |item| request(:delete, "/profiles/#{item.fetch('id')}") }
      end
      request(:delete, "/certificates/#{id}")
      id
    end
  end
end

return if $PROGRAM_NAME != __FILE__

case ARGV
in ['create-cert', type, csr_path, out_path]
  id, der = create_certificate(type, File.read(csr_path))
  File.binwrite(out_path, der)
  puts id
in ['find-cert', type, key_path, out_path]
  certificate = find_certificate(type, File.read(key_path)) or exit 3
  File.binwrite(out_path, certificate[:der])
  puts "#{certificate[:id]} #{certificate[:expires].utc.strftime('%Y-%m-%d')}"
in ['create-profile', type, identifier, certificate_id, out_path]
  id, content = create_profile(type, identifier, certificate_id)
  File.binwrite(out_path, content)
  puts id
in ['ensure-profile', type, identifier, certificate_id, out_path]
  id, content = ensure_profile(type, identifier, certificate_id)
  File.binwrite(out_path, content)
  puts id
in ['revoke-matching', key_path]
  revoke_matching(File.read(key_path)).each { |id| puts "Revoked certificate #{id}." }
in ['delete', ('certificates' | 'profiles') => kind, id]
  request(:delete, "/#{kind}/#{id}")
  puts "Deleted #{kind.chomp('s')} #{id}."
else
  warn 'usage: asc_signing.rb create-cert TYPE CSR OUT | find-cert TYPE KEY OUT | ' \
       'create-profile|ensure-profile TYPE BUNDLE_ID CERT_ID OUT | revoke-matching KEY | ' \
       'delete certificates|profiles ID'
  exit 64
end
