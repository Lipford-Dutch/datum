# For the board and calendar system tests (M7): ids are unique in a page
# (a label names its control by id), and touch input through the browser's
# own touch events.
module LayoutTestHelper
  def assert_unique_ids
    repeated = page.evaluate_script(<<~JS)
      Object.entries([ ...document.querySelectorAll("[id]") ].reduce((seen, el) => ({ ...seen, [el.id]: (seen[el.id] || 0) + 1 }), {}))
        .filter(([ , count ]) => count > 1).map(([ id ]) => id)
    JS
    assert_empty repeated, "ids used more than once in the page"
  end

  # A finger on the screen: :start, :move or :end at an element's middle
  # (or at x, y).
  def touch(type, element = nil, x: nil, y: nil)
    x, y = middle(element) if element
    points = type == :end ? [] : [ { x: x, y: y } ]
    page.driver.browser.execute_cdp("Input.dispatchTouchEvent", type: "touch#{type.to_s.capitalize}", touchPoints: points)
  end

  def middle(element)
    rect = page.evaluate_script("arguments[0].getBoundingClientRect().toJSON()", element)
    [ rect["x"] + rect["width"] / 2, rect["y"] + rect["height"] / 2 ]
  end
end
