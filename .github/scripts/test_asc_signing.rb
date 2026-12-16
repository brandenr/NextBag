#!/usr/bin/env ruby
# frozen_string_literal: true

# Offline tests for asc_signing.rb: the App Store Connect API is replaced by
# an in-memory fake, so nothing reaches Apple. Run with
#   ruby .github/scripts/test_asc_signing.rb

require 'minitest/autorun'
require_relative 'asc_signing'

# In-memory stand-in for the parts of the API the script uses.
class FakeAppStoreConnect
  attr_reader :certificates, :profiles, :deleted

  def initialize
    @certificates = []
    @profiles = []
    @deleted = []
    @next_id = 0
  end

  def add_certificate(type, key, not_after: Time.now + (365 * 86_400))
    id = "C#{@next_id += 1}"
    @certificates << { 'id' => id, 'type' => type,
                       'attributes' => { 'certificateContent' => Base64.strict_encode64(self.class.certificate(key, not_after).to_der) } }
    id
  end

  def add_profile(name, state: 'ACTIVE', expires: Time.now + (300 * 86_400), bundle: 'com.example.app')
    id = "P#{@next_id += 1}"
    @profiles << { 'id' => id, 'bundle' => bundle,
                   'attributes' => { 'name' => name, 'profileState' => state,
                                     'expirationDate' => expires.utc.iso8601,
                                     'profileContent' => Base64.strict_encode64("profile #{id}") } }
    id
  end

  def self.certificate(key, not_after)
    certificate = OpenSSL::X509::Certificate.new
    certificate.version = 2
    certificate.serial = rand(1..1_000_000)
    certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse('/CN=Test')
    certificate.public_key = key.public_key
    certificate.not_before = Time.now - 86_400
    certificate.not_after = not_after
    certificate.sign(key, OpenSSL::Digest.new('SHA256'))
    certificate
  end

  def call(method, path, body)
    uri = URI(path)
    query = URI.decode_www_form(uri.query.to_s).to_h
    case [method, uri.path]
    in [:get, '/certificates']
      { 'data' => @certificates.select { |c| c['type'] == query['filter[certificateType]'] } }
    in [:get, '/profiles']
      # Like the real filter, may return near matches; the script must check.
      { 'data' => @profiles.select { |p| p.dig('attributes', 'name').start_with?(query['filter[name]']) } }
    in [:get, %r{\A/profiles/(.+)/bundleId\z}]
      profile = @profiles.find { |p| p['id'] == Regexp.last_match(1) }
      { 'data' => { 'attributes' => { 'identifier' => profile['bundle'] } } }
    in [:get, '/bundleIds']
      { 'data' => [{ 'id' => 'B1', 'attributes' => { 'identifier' => query['filter[identifier]'] } }] }
    in [:post, '/profiles']
      name = body.dig(:data, :attributes, :name)
      id = add_profile(name)
      { 'data' => @profiles.find { |p| p['id'] == id } }
    in [:delete, %r{\A/(certificates|profiles)/(.+)\z}]
      kind = Regexp.last_match(1)
      id = Regexp.last_match(2)
      (kind == 'certificates' ? @certificates : @profiles).reject! { |item| item['id'] == id }
      @deleted << "#{kind}/#{id}"
      {}
    end
  end
end

class AscSigningTest < Minitest::Test
  KEY = OpenSSL::PKey::RSA.new(2048)
  OTHER_KEY = OpenSSL::PKey::RSA.new(2048)

  def setup
    @api = FakeAppStoreConnect.new
    api = @api
    Object.send(:define_method, :request) { |method, path, body = nil| api.call(method, path, body) }
  end

  def test_finds_only_the_certificate_made_from_the_key
    @api.add_certificate('DISTRIBUTION', OTHER_KEY)
    mine = @api.add_certificate('DISTRIBUTION', KEY)
    @api.add_certificate('MAC_INSTALLER_DISTRIBUTION', KEY)

    found = find_certificate('DISTRIBUTION', KEY.to_pem)

    assert_equal mine, found[:id]
    assert_equal KEY.public_key.to_der, OpenSSL::X509::Certificate.new(found[:der]).public_key.to_der
  end

  def test_skips_expired_certificates_and_prefers_the_latest
    @api.add_certificate('DISTRIBUTION', KEY, not_after: Time.now - 60)
    older = @api.add_certificate('DISTRIBUTION', KEY, not_after: Time.now + (10 * 86_400))
    newer = @api.add_certificate('DISTRIBUTION', KEY, not_after: Time.now + (200 * 86_400))

    assert_equal newer, find_certificate('DISTRIBUTION', KEY.to_pem)[:id]
    refute_equal older, newer
  end

  def test_no_match_for_another_key
    @api.add_certificate('DISTRIBUTION', OTHER_KEY)

    assert_nil find_certificate('DISTRIBUTION', KEY.to_pem)
  end

  def test_reuses_an_active_profile_named_for_the_certificate
    existing = @api.add_profile('NextBag CI IOS_APP_STORE C9')
    @api.add_profile('NextBag CI IOS_APP_STORE C99')

    id, = ensure_profile('IOS_APP_STORE', 'com.example.app', 'C9')

    assert_equal existing, id
    assert_empty @api.deleted
    assert_equal 2, @api.profiles.size
  end

  def test_ignores_a_same_named_profile_for_another_app
    other_app = @api.add_profile('NextBag CI IOS_APP_STORE C9', bundle: 'com.example.other')

    id, = ensure_profile('IOS_APP_STORE', 'com.example.app', 'C9')

    refute_equal other_app, id
    assert_empty @api.deleted
  end

  def test_replaces_an_invalid_or_expiring_profile
    invalid = @api.add_profile('NextBag CI MAC_APP_STORE C9', state: 'INVALID')
    expiring = @api.add_profile('NextBag CI MAC_APP_STORE C9', expires: Time.now + 3600)

    id, = ensure_profile('MAC_APP_STORE', 'com.example.app', 'C9')

    assert_equal ["profiles/#{invalid}", "profiles/#{expiring}"], @api.deleted
    assert_equal [id], @api.profiles.map { |p| p['id'] }
  end

  def test_revokes_only_certificates_made_from_the_key
    other = @api.add_certificate('DISTRIBUTION', OTHER_KEY)
    distribution = @api.add_certificate('DISTRIBUTION', KEY)
    installer = @api.add_certificate('MAC_INSTALLER_DISTRIBUTION', KEY)
    profile = @api.add_profile("NextBag CI IOS_APP_STORE #{distribution}")
    kept_profile = @api.add_profile("NextBag CI IOS_APP_STORE #{other}")

    revoked = revoke_matching(KEY.to_pem)

    assert_equal [distribution, installer], revoked
    assert_equal [other], @api.certificates.map { |c| c['id'] }
    assert_equal [kept_profile], @api.profiles.map { |p| p['id'] }
    assert_includes @api.deleted, "profiles/#{profile}"
  end
end
