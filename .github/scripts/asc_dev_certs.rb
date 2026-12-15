#!/usr/bin/env ruby
# frozen_string_literal: true

# Keeps CI from piling up Apple Development certificates.
#
# `xcodebuild archive -allowProvisioningUpdates` creates a development
# certificate on a fresh runner, and its private key is lost when the job's
# temporary keychain is deleted. Apple limits active development
# certificates, so the TestFlight workflow records the existing ones before
# archiving and afterwards revokes a certificate only when it is both new
# since that snapshot and present in the run's own keychain. Someone else's
# certificate created at the same time is left alone.
#
#   asc_dev_certs.rb list > before.txt
#   asc_dev_certs.rb revoke-new before.txt keychain-certs.pem
#
# Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (an App Store Connect API
# key; revoking certificates needs the Admin role).

require 'base64'
require 'json'
require 'net/http'
require 'openssl'
require 'set'
require 'uri'

API = 'https://api.appstoreconnect.apple.com/v1'
DEV_TYPES = %w[DEVELOPMENT IOS_DEVELOPMENT MAC_APP_DEVELOPMENT].freeze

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

def request(method, path)
  uri = URI("#{API}#{path}")
  req = Net::HTTP.const_get(method.capitalize).new(uri)
  req['Authorization'] = "Bearer #{token}"
  res = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(req) }
  raise "#{method.upcase} #{uri.path} failed: HTTP #{res.code} #{res.body}" unless res.is_a?(Net::HTTPSuccess)

  res.body.to_s.empty? ? {} : JSON.parse(res.body)
end

# [{ id:, serial: }] for the team's development certificates.
def development_certificates
  query = URI.encode_www_form(
    'filter[certificateType]' => DEV_TYPES.join(','),
    'fields[certificates]' => 'serialNumber',
    'limit' => 200
  )
  request(:get, "/certificates?#{query}").fetch('data').map do |cert|
    { id: cert.fetch('id'), serial: normalized_serial(cert.dig('attributes', 'serialNumber').to_s) }
  end
end

def normalized_serial(hex) = hex.delete(':').upcase.sub(/\A0+/, '')

# Serial numbers of every certificate in a PEM bundle (the run's keychain).
def keychain_serials(pem_path)
  File.read(pem_path)
      .scan(/-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----/m)
      .map { |pem| normalized_serial(OpenSSL::X509::Certificate.new(pem).serial.to_s(16)) }
      .to_set
end

# Certificates this run created: new since the snapshot and in its keychain.
def owned_new_ids(certificates, before_ids, serials)
  certificates.reject { |cert| before_ids.include?(cert[:id]) }
              .select { |cert| serials.include?(cert[:serial]) }
              .map { |cert| cert[:id] }
end

return if $PROGRAM_NAME != __FILE__

case ARGV
in ['list']
  puts development_certificates.map { |cert| cert[:id] }
in ['revoke-new', before_path, keychain_pem_path]
  before = File.readlines(before_path, chomp: true).to_set
  created = owned_new_ids(development_certificates, before, keychain_serials(keychain_pem_path))
  created.each do |id|
    request(:delete, "/certificates/#{id}")
    puts "Revoked development certificate #{id} created by this run."
  end
  puts 'No new development certificates to revoke.' if created.empty?
else
  warn 'usage: asc_dev_certs.rb list | revoke-new BEFORE_FILE KEYCHAIN_PEM'
  exit 64
end
