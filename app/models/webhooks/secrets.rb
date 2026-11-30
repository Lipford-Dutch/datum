# Webhook secrets are kept encrypted with a key derived from the install's
# secret_key_base (they must be read back to sign each delivery, so a
# digest will not do). Shown in full once, when made.
module Webhooks::Secrets
  def self.generate = "whsec_#{SecureRandom.base58(32)}"

  def self.encrypt(secret) = encryptor.encrypt_and_sign(secret)

  def self.decrypt(ciphertext) = encryptor.decrypt_and_verify(ciphertext)

  def self.encryptor
    ActiveSupport::MessageEncryptor.new(Rails.application.key_generator.generate_key("datum webhook secrets", 32))
  end

  # The signature header's value for body: sha256=<hex HMAC-SHA256 of the body>.
  def self.signature(secret, body) = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", secret, body)}"
end
