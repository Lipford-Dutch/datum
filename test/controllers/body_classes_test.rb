require "test_helper"

# A stored body or a form's text is drawn with the classes datum writes and no
# others (BodyClasses); its elements, words and what is stored stay. What the
# real editor saves is in test/system/body_classes_test.rb.
class BodyClassesTest < ActionDispatch::IntegrationTest
  WRITTEN = <<~HTML.freeze
    <figure class="lexxy-content__table-wrapper"><table><tbody><tr><th class="lexxy-content__table-cell--header">Post</th></tr></tbody></table></figure>
    <ul><li class="lexxy-nested-listitem"><ul><li>Deeper</li></ul></li></ul>
    <div class="attachment-gallery attachment-gallery--2">Gallery</div>
    <figure class="attachment attachment--preview"><figcaption class="attachment__caption">Caption</figcaption></figure>
    <figure class="attachment attachment--file attachment--pdf"><span class="attachment__name">Name</span> <span class="attachment__size">Size</span></figure>
    <p><span class="mention">Sam</span> <span class="embed__placeholder">Gone</span></p>
  HTML
  OTHERS = %(<div class="sample-panel mention sample-panel--wide">Boxed</div><p class="dialog">Plain</p>)

  setup do
    @page = pages(:handbook)
    store(@page, WRITTEN + OTHERS)
    @comment = Comment.create!(page: @page, member: members(:editor), body: "<p>x</p>")
    store(@comment, WRITTEN + OTHERS)
  end

  test "a body on its page, in a comment and through a public link keeps the classes datum writes, and no others" do
    token = Sharing.new(members(:owner), @page).create_link.token
    get public_link_page_path(token: token)
    assert_drawn css_select(".page-body .lexxy-content").sole

    sign_in_as members(:viewer)
    get page_path(@page)
    assert_drawn css_select(".page-body .lexxy-content").sole
    assert_drawn css_select(".comment__body .lexxy-content").sole
    assert_includes @page.reload.body.body.to_html, "sample-panel", "what is stored is not changed"
  end

  test "every class on the list is one of those drawn" do
    assert_empty BodyClasses::NAMES - classes_in(WRITTEN), "add each class to WRITTEN"
  end

  test "a body with an embedded view keeps the view's own markup" do
    view = create_jobs_table.table.default_view
    store(@page, %(<p class="dialog">Plain</p><action-text-attachment sgid="#{view.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>))
    sign_in_as members(:viewer)
    get page_path(@page)
    assert_select ".page-body .lexxy-content > p:not([class])", "Plain"
    assert_select ".page-body .embed [data-controller=grid]"
  end

  test "a form's introduction keeps its simple markup and words without other classes" do
    table = create_jobs_table.table
    form = Views::Edit.new(members(:owner), table).create("name" => "Request", "layout" => "form").view
    assert Views::Edit.new(members(:owner), table).update(form, "form" => { "intro" => %(<b class="dialog mention">Bold</b> words\n\nMore) }).ok?
    sign_in_as members(:viewer)
    get page_view_path(table, form)
    assert_equal %(<p><b class="mention">Bold</b> words</p>\n\n<p>More</p>), css_select(".form-card__intro").first.inner_html
  end

  test "the editor shows a file by datum's own view of it, not by markup stored with it" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.txt", content_type: "text/plain")
    store(@page, %(<p>x</p><action-text-attachment sgid="#{blob.attachable_sgid}" url="/x" content-type="text/plain" content="&lt;p&gt;stored&lt;/p&gt;"></action-text-attachment>))
    sign_in_as members(:editor)
    get page_path(@page, edit: "body")
    attachment = Nokogiri::HTML5.fragment(css_select("lexxy-editor.page-body").first["value"]).at_css("action-text-attachment")
    assert_nil attachment["content"]
    assert_equal [ rails_blob_path(blob, only_path: true), blob.attachable_sgid ], [ attachment["url"], attachment["sgid"] ]
  end

  private
    # Stored as it is, without the editor.
    def store(record, html)
      record.update!(body: "<p>x</p>") unless record.rich_text_body
      ActionText::RichText.where(record: record).update_all(body: html)
      record.reload
    end

    def classes_in(html) = Nokogiri::HTML5.fragment(html).css("[class]").flat_map { it["class"].split }.uniq

    def assert_drawn(body)
      assert_equal classes_in(WRITTEN).sort, classes_in(body.inner_html).sort
      assert_equal "mention", body.at_css("div:not(.attachment-gallery)")["class"]
      assert_equal Nokogiri::HTML5.fragment(WRITTEN + OTHERS).text.split, body.text.split
    end
end
