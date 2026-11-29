# Inlines a vendored Lucide icon (app/assets/images/icons) so it takes the
# current text color. Icons are decorative; label the control, not the icon.
module IconsHelper
  ICON_DIR = Rails.root.join("app/assets/images/icons")

  def icon(name, class_name: "icon")
    name = name.to_s
    raise ArgumentError, "unknown icon #{name.inspect}" unless name.match?(/\A[a-z0-9-]+\z/)

    svg = IconsHelper.svg(name)
    svg.sub("<svg", %(<svg class="#{ERB::Util.html_escape(class_name)}" aria-hidden="true" focusable="false")).html_safe
  end

  # Read once per process; the files never change at runtime.
  def self.svg(name)
    @svgs ||= {}
    @svgs[name] ||= begin
      path = ICON_DIR.join("#{name}.svg")
      raise ArgumentError, "unknown icon #{name.inspect}" unless path.file?
      path.read.gsub(/\s*\n\s*/, " ").strip
    end
  end
end
