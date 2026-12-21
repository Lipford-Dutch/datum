# Part of Tables::Duplicate: the copy's fields, in four passes, answering
# { source key => copy key } (key_map).
#
#   1. typed fields: their options, select choices with their ids and colors;
#      an autonumber starts again from 1.
#   2. links. A link to the source itself links to the copy, made once with
#      its partner (renamed to the source partner's name), so a table that
#      links to itself comes out with the same link fields. A link to
#      another table is made with a partner there (Fields::Shape), only with
#      copy_links and when the member may change that table.
#   3. lookups and rollups whose link was copied.
#   4. formulas whose every field was copied, with their references remapped.
#
# Whatever is not copied is named in left_out, in the source's order.
class Tables::Duplicate::Fields
  attr_reader :key_map, :self_links

  def initialize(member, source, copy, copy_links:)
    @member = member
    @source = source
    @copy = copy
    @copy_links = copy_links
    @access = Access.new(member)
    @key_map = {}
    @self_links = {} # { source key => copy key } of the links from the source to itself, one per pair
    @skipped = []
    @self_partners = []
  end

  def call
    primary
    others.reject { it.link? || it.computed? }.each { plain(it) }
    others.select(&:link?).each { link(it) }
    others.select { it.type.in?(%w[lookup rollup]) }.each { through_link(it) }
    formulas
    @copy.fields.reload.ordered.each_with_index { |field, index| field.update_column(:position, index) if field.position != index }
    @copy.fields.reload
    self
  end

  # The source keys of both sides of each link to itself.
  def self_link_keys = self_links.keys + @self_partners

  # The names of the fields left out, in the source's order.
  def left_out = source_fields.select { it.key.in?(@skipped) }.map(&:name)

  private
    def source_fields = @source_fields ||= @source.fields.ordered.to_a

    def others = source_fields.reject(&:primary?)

    def shape = @shape ||= Fields::Shape.new(@member, @copy)

    def primary
      source_primary = source_fields.find(&:primary?) or return
      copy_primary = @copy.primary_field
      copy_primary.update!(name: source_primary.name, options: source_primary.options.deep_dup)
      key_map[source_primary.key] = copy_primary.key
    end

    def plain(field)
      options = field.options.deep_dup
      options["last"] = 0 if field.type == "autonumber"
      key_map[field.key] = @copy.fields.create!(name: field.name, type: field.type, position: field.position, options: options).key
    end

    def link(field)
      return if key_map.key?(field.key) # the partner of a link to itself, made with it

      target = field.value_type.target
      return skip(field) unless target
      return self_link(field) if target.id == @source.id
      return skip(field) unless @copy_links && @access.allow?(:edit, target)

      made = add_link(field, target.id) or return skip(field)
      key_map[field.key] = made.key
    end

    def self_link(field)
      made = add_link(field, @copy.id) or return skip(field)
      key_map[field.key] = made.key
      self_links[field.key] = made.key
      source_partner = field.value_type.partner
      copy_partner = Field.find_by(id: made.options["partner"])
      return unless source_partner && copy_partner

      copy_partner.update!(name: source_partner.name, position: source_partner.position,
        options: copy_partner.options.merge("many" => source_partner.value_type.many?))
      key_map[source_partner.key] = copy_partner.key
      @self_partners << source_partner.key
    end

    def add_link(field, table_id)
      result = shape.add(name: field.name, type: "link", options: { "table" => table_id, "many" => field.value_type.many? })
      return unless result.ok?

      result.field.update_column(:position, field.position)
      result.field
    end

    def through_link(field)
      new_link = key_map[field.options["link"]] or return skip(field)

      options = field.options.deep_dup
      options["link"] = new_link
      source_link = source_fields.find { it.key == field.options["link"] }
      options["field"] = key_map[options["field"]] || options["field"] if source_link&.options&.dig("table") == @source.id
      key_map[field.key] = @copy.fields.create!(name: field.name, type: field.type, position: field.position, options: options).key
    end

    # Created first, so each gets its key, then their {f<id>} references
    # are rewritten. A formula reading a field left out is left out too.
    def formulas
      kept = others.select { it.type == "formula" }
      loop do
        kept_keys = kept.map(&:key)
        dropped = kept.reject { |field| references(field).all? { key_map.key?(it) || kept_keys.include?(it) } }
        break if dropped.empty?

        kept -= dropped
      end
      others.select { it.type == "formula" && !kept.include?(it) }.each { skip(it) }
      pairs = kept.map do |field|
        created = @copy.fields.create!(name: field.name, type: "formula", position: field.position, options: field.options.deep_dup)
        key_map[field.key] = created.key
        [ field, created ]
      end
      pairs.each do |original, created|
        canonical = original.options["formula"].to_s.gsub(/\{(f\d+)\}/) { "{#{key_map.fetch(Regexp.last_match(1), Regexp.last_match(1))}}" }
        created.update_column(:options, created.options.merge("formula" => canonical))
      end
    end

    # The source keys a formula names that are fields of the source.
    def references(field)
      known = source_fields.map(&:key)
      field.options["formula"].to_s.scan(/\{(f\d+)\}/).flatten.select { known.include?(it) }
    end

    def skip(field) = @skipped << field.key
end
