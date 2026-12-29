# Where a webhook may send (M11): only http and https, to a host whose
# every address is on the public internet. Loopback, private and shared
# addresses (127/8, 10/8, 172.16/12, 192.168/16, 100.64/10, ::1, fc00::/7),
# the benchmarking range 198.18/15, and the IPv6 ranges that reach IPv4
# hosts through translation (NAT64 64:ff9b::/96 and 64:ff9b:1::/48, 6to4
# 2002::/16, Teredo 2001::/32) are refused unless the webhook allows private addresses (an owner's
# choice, off by default, for a self-hosted service on the same network or
# machine). Link-local addresses (169.254/16, where cloud metadata lives,
# and fe80::/10), the other addresses clouds serve metadata at (METADATA),
# unspecified, multicast, broadcast and reserved ones are always refused, a
# metadata address written through an IPv6 translation range too.
#
# The host is resolved when the webhook is saved and again before every
# send, and the request is made to the address that was checked (pinned),
# so a DNS answer that changes between the check and the send cannot point
# it at the install's own network.
class Webhooks::Address
  # A refused URL or address. The message is a sentence for the owner.
  class Refused < StandardError; end

  SCHEMES = %w[http https].freeze
  MAXIMUM = 2_000
  RESOLVE_TIMEOUT = 3 # seconds

  # Where a cloud answers its machines' questions, credentials among them:
  # link-local everywhere, and AWS on IPv6, Google on IPv6, Alibaba, Azure's
  # host (a public address), Oracle (IPv4 and IPv6) and Scaleway on IPv6.
  METADATA = %w[169.254.0.0/16 fd00:ec2::/32 fd20:ce::254 100.100.100.200 168.63.129.16 192.0.0.192 fd00:c1::a9fe:a9fe fd00:42::42].map { IPAddr.new(it) }.freeze
  ALWAYS_REFUSED = (METADATA + %w[0.0.0.0/8 224.0.0.0/4 240.0.0.0/4 255.255.255.255/32 :: fe80::/10 ff00::/8].map { IPAddr.new(it) }).freeze
  # NAT64 ranges, and the prefix lengths each may be used with (RFC 6052,
  # RFC 8215): the length says where in the address the IPv4 one is.
  NAT64 = { IPAddr.new("64:ff9b::/96") => [ 96 ], IPAddr.new("64:ff9b:1::/48") => [ 48, 56, 64, 96 ] }.freeze
  SIX_TO_FOUR = IPAddr.new("2002::/16")
  PRIVATE = %w[127.0.0.0/8 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 198.18.0.0/15 ::1 fc00::/7
    64:ff9b::/96 64:ff9b:1::/48 2002::/16 2001::/32].map { IPAddr.new(it) }.freeze

  class << self
    # How hosts are resolved: a callable from a host to its addresses (text).
    # Tests replace it; datum resolves with the system resolver.
    attr_writer :resolver

    def resolver
      @resolver ||= ->(host) { Addrinfo.getaddrinfo(host, nil, nil, :STREAM, timeout: RESOLVE_TIMEOUT).map(&:ip_address).uniq }
    end
  end

  # The URL, parsed, if it may be used at all (scheme, host, length). Raises Refused.
  def self.parse(url)
    text = url.to_s.strip
    raise Refused, "A webhook needs a URL." if text.empty?
    raise Refused, "The URL is longer than #{MAXIMUM} characters." if text.length > MAXIMUM

    uri = URI.parse(text)
    raise Refused, "The URL must start with http:// or https://." unless uri.scheme&.downcase.in?(SCHEMES) && uri.is_a?(URI::HTTP)
    raise Refused, "The URL needs a host, like https://example.com/hook." if uri.host.blank?
    raise Refused, "The URL may not hold a user name or password." if uri.userinfo.present?

    uri
  rescue URI::InvalidURIError
    raise Refused, "The URL is not a web address."
  end

  # [uri, the address to connect to] once every address of the host may be
  # used. Raises Refused with a sentence.
  def self.check(url, allow_private: false)
    uri = parse(url)
    host = uri.hostname
    addresses = begin
      Array(resolver.call(host))
    rescue SocketError, Socket::ResolutionError, IOError, SystemCallError
      []
    end
    raise Refused, "#{host} cannot be found." if addresses.empty?

    addresses.each { refuse!(host, it, allow_private) }
    [ uri, addresses.first ]
  end

  def self.allowed_private_cidrs
    raw = ENV["DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS"].to_s
    return [] if raw.strip.empty?

    raw.split(",").filter_map do |entry|
      cidr = entry.strip
      next if cidr.empty?

      IPAddr.new(cidr)
    rescue IPAddr::InvalidAddressError, IPAddr::InvalidPrefixError
      nil
    end
  end

  def self.refuse!(host, address, allow_private)
    ip = IPAddr.new(address.to_s.sub(/%.*\z/, ""))
    ip = ip.native if ip.ipv4_mapped? || ip.ipv4_compat?
    if ALWAYS_REFUSED.any? { it.include?(ip) } || translated(ip).any? { |inner| METADATA.any? { it.include?(inner) } }
      raise Refused, "#{host} is at #{ip}, a link-local or reserved address, which webhooks may not reach."
    end
    if !allow_private && PRIVATE.any? { it.include?(ip) } && allowed_private_cidrs.none? { it.include?(ip) }
      raise Refused, "#{host} is at #{ip}, a private address on this machine's network. An owner can allow private addresses for this webhook."
    end
  rescue IPAddr::InvalidAddressError
    raise Refused, "#{host} has an address datum cannot read."
  end

  # The IPv4 addresses an IPv6 one may reach through translation: every
  # reading, as only the network knows the length of its own NAT64 prefix.
  def self.translated(ip)
    return [] unless ip.ipv6?

    bits = ip.to_i
    found = NAT64.filter_map { |range, lengths| lengths if range.include?(ip) }.flatten.map { nat64_inner(bits, it) }
    found << (bits >> 80) if SIX_TO_FOUR.include?(ip)
    found.map { IPAddr.new(it & 0xffff_ffff, Socket::AF_INET) }
  end

  # RFC 6052 §2.3: the 32 bits after the prefix, leaving out bits 64 to 71.
  def self.nat64_inner(bits, length)
    return bits if length == 96

    without_gap = ((bits >> 64) << 56) | (bits & (2**56 - 1))
    without_gap >> (120 - length - 32)
  end
  private_class_method :nat64_inner
end
