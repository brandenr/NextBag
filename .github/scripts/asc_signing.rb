#!/usr/bin/env ruby
# frozen_string_literal: true

# Makes a short-lived App Store signing setup through the App Store Connect
# API, so the TestFlight workflow doesn't depend on cloud-managed signing
# (Apple refuses that for some Admin keys too).
#
#   asc_signing.rb create-cert TYPE CSR_PEM OUT_CER     # prints the certificate id
#   asc_signing.rb create-profile TYPE BUNDLE_ID CERT_ID OUT_FILE  # prints the profile id
#   asc_signing.rb delete certificates|profiles ID
#
# TYPE is an App Store Connect certificateType (DISTRIBUTION,
# MAC_INSTALLER_DISTRIBUTION) or profileType (IOS_APP_STORE, MAC_APP_STORE).
# The private key never leaves the run, so the workflow deletes everything it
# created when it finishes; uploaded builds keep working.
#
# Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (an App Store Connect API
# key with the Admin role, which certificates and profiles need).

require 'base64'
require 'json'
require 'net/http'
require 'openssl'
require 'uri'

API = 'https://api.appstoreconnect.apple.com/v1'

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

def create_profile(type, identifier, certificate_id)
  body = {
    data: {
      type: 'profiles',
      attributes: { name: "NextBag CI #{type} #{Time.now.utc.strftime('%Y%m%d%H%M%S')}", profileType: type },
      relationships: {
        bundleId: { data: { type: 'bundleIds', id: bundle_id_resource(identifier) } },
        certificates: { data: [{ type: 'certificates', id: certificate_id }] }
      }
    }
  }
  data = request(:post, '/profiles', body).fetch('data')
  [data.fetch('id'), Base64.decode64(data.dig('attributes', 'profileContent'))]
end

return if $PROGRAM_NAME != __FILE__

case ARGV
in ['create-cert', type, csr_path, out_path]
  id, der = create_certificate(type, File.read(csr_path))
  File.binwrite(out_path, der)
  puts id
in ['create-profile', type, identifier, certificate_id, out_path]
  id, content = create_profile(type, identifier, certificate_id)
  File.binwrite(out_path, content)
  puts id
in ['delete', ('certificates' | 'profiles') => kind, id]
  request(:delete, "/#{kind}/#{id}")
  puts "Deleted #{kind.chomp('s')} #{id}."
else
  warn 'usage: asc_signing.rb create-cert TYPE CSR OUT | create-profile TYPE BUNDLE_ID CERT_ID OUT | ' \
       'delete certificates|profiles ID'
  exit 64
end
