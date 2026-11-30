# For the phone system tests (M14): a phone's sizes, and one check of a
# screen's phone rules, measured in the browser.
module PhoneTestHelper
  # Portrait and landscape of a small and a large phone.
  SIZES = [ [ 360, 640 ], [ 640, 360 ], [ 414, 896 ], [ 896, 414 ] ].freeze

  # What breaks the phone rules on the screen shown: the page scrolls
  # sideways; an input under 16px (iOS zooms on it); a tap target under 44px
  # wide or tall (a checkbox counts with its label's line; a link inside a sentence
  # is text, not a target); a control with no name; a heading that skips a
  # level. Only what is visible counts.
  PROBLEMS_JS = <<~JS.freeze
    (() => {
      const problems = []
      const shown = el => {
        const rect = el.getBoundingClientRect(), style = getComputedStyle(el)
        return rect.width > 0 && rect.height > 0 && style.visibility !== "hidden" && !el.closest("[inert], .visually-hidden, .skip-link, .form-card__honeypot")
      }
      const say = el => `${el.tagName.toLowerCase()}.${String(el.className).trim().replace(/\\s+/g, ".")} "${(el.getAttribute("aria-label") || el.textContent || el.value || "").trim().slice(0, 40)}"`
      const root = document.documentElement
      if (root.scrollWidth > root.clientWidth) problems.push(`the page scrolls sideways: ${root.scrollWidth}px in ${root.clientWidth}px`)

      document.querySelectorAll("input:not([type=hidden]):not([type=checkbox]):not([type=radio]):not([type=file]), select, textarea, [contenteditable=true]").forEach(el => {
        if (shown(el) && parseFloat(getComputedStyle(el).fontSize) < 16) problems.push(`input under 16px: ${say(el)}`)
      })

      const controls = "a[href], button, input:not([type=hidden]), select, textarea, summary, [role=button], [role=treeitem], [role=menuitem], [tabindex='0'], [data-action*='click']"
      document.querySelectorAll(controls).forEach(el => {
        if (!shown(el) || el.matches("[contenteditable], lexxy-editor *:not(button)")) return
        if (el.matches("a") && el.closest("p, dd, .page-body, .lexxy-content, .hint, .comment__body, .notification__excerpt")) return
        const target = el.matches("input[type=checkbox], input[type=radio]") ? (el.closest(".field--check, label") || el) : el
        const { width, height } = target.getBoundingClientRect()
        if (height < 43.5 || width < 43.5) problems.push(`tap target ${Math.round(width)}×${Math.round(height)}px: ${say(el)}`)
      })

      document.querySelectorAll("input:not([type=hidden]), select, textarea, button").forEach(el => {
        if (!shown(el)) return
        const named = el.labels?.length || el.getAttribute("aria-label") || el.getAttribute("aria-labelledby") || el.title ||
          (el.matches("button, input[type=submit]") && (el.textContent.trim() || el.value))
        if (!named) problems.push(`control with no name: ${say(el)}`)
      })

      let last = 0
      document.querySelectorAll("h1, h2, h3, h4, h5, h6").forEach(heading => {
        if (!shown(heading)) return
        const level = Number(heading.tagName[1])
        if (level > last + 1) problems.push(`heading h${level} after h${last}: ${say(heading)}`)
        last = level
      })
      return problems
    })()
  JS

  def phone_problems
    page.evaluate_script(PROBLEMS_JS)
  end

  # The screen shown keeps the phone rules at every phone size. ready: what
  # to wait for after a resize (a layout drawn by script).
  def assert_phone_ready(name, ready: nil)
    SIZES.each do |width, height|
      page.current_window.resize_to(width, height)
      assert_selector(*Array(ready)) if ready
      problems = []
      # A resize lays the page out again; ask until it settles.
      3.times do
        problems = phone_problems
        break if problems.empty?

        sleep 0.2
      end
      assert_empty problems, "#{name} at #{width}x#{height}:\n#{problems.join("\n")}"
    end
  end

  def wait_for(seconds = Capybara.default_max_wait_time)
    deadline = Time.current + seconds
    sleep 0.05 until yield || Time.current > deadline
    assert yield, "waited #{seconds} seconds"
  end

  def phone_size
    page.current_window.resize_to(*SIZES.first)
  end

  def desktop_size
    page.current_window.resize_to(1280, 800)
  end
end
