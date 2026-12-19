require "base64"

# Webhook secrets are kept encrypted with a key derived from the install's
# secret_key_base (they must be read back to sign each delivery, so a
# digest will not do). Shown in full once, when made.
module Webhooks::Secrets
  FORMATS = %w[datum standard].freeze
  STANDARD_PREFIX = "whsec_".freeze

  def self.generate(format: "datum")
    if format == "standard"
      "#{STANDARD_PREFIX}#{Base64.strict_encode64(SecureRandom.random_bytes(32))}"
    else
      "#{STANDARD_PREFIX}#{SecureRandom.base58(32)}"
    end
  end

  def self.encrypt(secret) = encryptor.encrypt_and_sign(secret)

  def self.decrypt(ciphertext) = encryptor.decrypt_and_verify(ciphertext)

  def self.encryptor
    ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key("datum webhook secrets", 32))
  end

  # The signature header's value for body: sha256=<hex HMAC-SHA256 of the body>.
  def self.signature(secret, body) = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, body)}"

  # Standard Webhooks signature: v1,<base64 HMAC-SHA256 of "#{id}.#{timestamp}.#{body}">
  # signed with the base64-decoded key after the whsec_ prefix.
  def self.standard_signature(secret, id:, timestamp:, body:)
    key = decode_standard_secret(secret)
    mac = OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{timestamp}.#{body}")
    "v1,#{Base64.strict_encode64(mac)}"
  end

  def self.headers(secret:, event:, delivery_id:, timestamp:, body:, signing_format: "datum")
    if signing_format == "standard"
      webhook_id = delivery_id.to_s.start_with?("msg_") ? delivery_id.to_s : "msg_#{delivery_id}"
      {
        "X-Datum-Event" => event,
        "webhook-id" => webhook_id,
        "webhook-timestamp" => timestamp.to_s,
        "webhook-signature" => standard_signature(secret, id: webhook_id, timestamp: timestamp, body: body)
      }
    else
      {
        "X-Datum-Event" => event,
        "X-Datum-Delivery" => delivery_id.to_s,
        "X-Datum-Timestamp" => timestamp.to_s,
        "X-Datum-Signature" => signature(secret, body)
      }
    end
  end

  def self.decode_standard_secret(secret)
    raw = secret.to_s.delete_prefix(STANDARD_PREFIX)
    Base64.strict_decode64(raw)
  rescue ArgumentError
    raw
  end
  private_class_method :decode_standard_secret
end
