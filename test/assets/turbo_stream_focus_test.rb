require "test_helper"

# application.js shows stream messages in place of Turbo's renderer until
# turbo-rails has its fix for the focus (#216). When this fails, turbo-rails
# has changed: if withPreservedFocus asks whether the focus was lost, take
# ours out; else bring it up to date.
class TurboStreamFocusTest < ActiveSupport::TestCase
  TURBO = Turbo::Engine.root.join("app/assets/javascripts/turbo.js").read

  test "Turbo's renderer is the one application.js stands in for" do
    assert_includes TURBO, <<~JS
      class StreamMessageRenderer {
        render({fragment: fragment}) {
          Bardo.preservingPermanentElements(this, getPermanentElementMapForFragment(fragment), (() => {
            withAutofocusFromFragment(fragment, (() => {
              withPreservedFocus((() => {
                document.documentElement.appendChild(fragment);
              }));
            }));
          }));
        }
    JS
    assert_includes TURBO, <<~JS
      async function withPreservedFocus(callback) {
        const [activeElementBeforeRender, activeElementAfterRender] = await around(callback, (() => document.activeElement));
        const restoreFocusTo = activeElementBeforeRender && activeElementBeforeRender.id;
        if (restoreFocusTo) {
          const elementToFocus = document.getElementById(restoreFocusTo);
          if (elementIsFocusable(elementToFocus) && elementToFocus != activeElementAfterRender) {
            elementToFocus.focus();
          }
        }
      }
    JS
    assert_includes TURBO, "streamMessageRenderer=new StreamMessageRenderer;"
  end
end
