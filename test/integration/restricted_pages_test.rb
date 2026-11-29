require "test_helper"

# A restricted page, over HTTP: hidden from members without a share in every
# list and every URL, answered 404 as if it did not exist; and the share page
# that changes it.
class RestrictedPagesTest < ActionDispatch::IntegrationTest
  setup do
    # Projects (and Plans, Drawings under it) restricted to the owner.
    @projects = pages(:projects)
    Sharing.new(members(:owner), @projects).restrict
  end

  test "a restricted page is not in the sidebar of a member without a share" do
    sign_in_as members(:editor)
    get root_page_children_path
    assert_response :success
    assert_no_match "Projects", response.body
    assert_match "Handbook", response.body

    get page_children_path(@projects)
    assert_response :not_found
  end

  test "a restricted page is not on home for a member without a share" do
    @projects.touch
    sign_in_as members(:editor)
    get root_path
    assert_select "main .list__item", text: /Handbook/
    assert_select "main .list__item", text: /Projects|Plans|Drawings/, count: 0
  end

  test "a page in the trash under a restricted page is not in the trash list of a member without a share" do
    pages(:drawings).trash
    sign_in_as members(:editor)
    get trash_path
    assert_response :success
    assert_select "#" + ActionView::RecordIdentifier.dom_id(pages(:drawings), :trashed), count: 0
    assert_select "#" + ActionView::RecordIdentifier.dom_id(pages(:old_notes), :trashed)

    post trash_page_restoration_path(pages(:drawings))
    assert_response :not_found
  end

  test "a restricted table's rows are not in the row JSON for a member without a share" do
    jobs = create_jobs_table(parent: pages(:plans))
    sign_in_as members(:editor)
    get page_rows_path(jobs.table, format: :json)
    assert_response :not_found
    get page_path(jobs.roof)
    assert_response :not_found
    patch page_values_path(jobs.roof), params: { values: { jobs.price.key => "1" } }, as: :json
    assert_response :not_found
  end

  test "a file under a restricted page answers 404 to a member without a share" do
    file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plans"), filename: "plans.txt", content_type: "text/plain")
    pages(:plans).update!(body: ActionText::Content.new("<p>Plans</p>").append_attachables([ file ]))
    jobs = create_jobs_table(parent: pages(:plans))
    photos = add_field(jobs.table, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("site photo"), "text/plain", original_filename: "site.txt")
    Rows::Write.new(members(:owner)).update(jobs.roof, { photos.key => [ upload ] })
    photo = jobs.roof.reload.files.sole.blob

    sign_in_as members(:editor)
    [ file, photo ].each do |blob|
      get rails_blob_path(blob)
      assert_response :not_found, blob.filename.to_s
      get rails_service_blob_proxy_path(blob.signed_id, blob.filename)
      assert_response :not_found, blob.filename.to_s
    end
  end

  test "a member with a share gets in, and their own sidebar shows the page" do
    Sharing.new(members(:owner), @projects).add(members(:editor), "edit")
    sign_in_as members(:editor)
    get page_path(pages(:drawings))
    assert_response :success
    get root_page_children_path
    assert_match "Projects", response.body
  end

  test "a page a member may see names no restricted page above it they may not" do
    drawings = pages(:drawings)
    sharing = Sharing.new(members(:owner), drawings)
    sharing.restrict
    sharing.add(members(:editor), "edit")
    Page.add(parent: drawings, created_by: members(:owner), title: "Sketches").trash
    sign_in_as members(:editor)

    get page_path(drawings)
    assert_response :success
    assert_select ".breadcrumb", count: 0
    assert_no_match(/Projects|Plans/, response.body.sub(/<title>.*<\/title>/, ""))
    get trash_path
    assert_select "li", text: /Sketches.*from Drawings/m
    get edit_page_move_path(drawings, within: drawings.id)
    assert_no_match(/Projects|Plans/, response.body)
  end

  test "a viewer with an edit share cannot edit" do
    Sharing.new(members(:owner), @projects).add(members(:viewer), "edit")
    sign_in_as members(:viewer)

    get page_path(pages(:plans))
    assert_response :success
    assert_select "form[action='#{page_path(pages(:plans))}']", count: 0
    patch page_path(pages(:plans)), params: { page: { title: "Mine" } }
    assert_response :not_found
    patch page_body_path(pages(:plans)), params: { page: { body: "<p>Mine</p>", body_version: 0 } }
    assert_response :not_found
    get page_sharing_path(pages(:plans))
    assert_response :not_found
    assert_equal "Plans", pages(:plans).reload.title
  end

  test "an owner always gets in, with no share at all" do
    assert_empty @projects.shares
    sign_in_as members(:owner)
    get page_path(pages(:drawings))
    assert_response :success
    patch page_path(pages(:drawings)), params: { page: { title: "Drawings, owned" } }
    assert_equal "Drawings, owned", pages(:drawings).reload.title
  end

  test "the share page: restrict, add, change, remove, open" do
    handbook = pages(:handbook)
    sign_in_as members(:editor)

    get page_sharing_path(handbook)
    assert_select "button", text: "Restrict to named members"
    patch page_sharing_path(handbook), params: { restricted: "1" }
    assert_redirected_to page_sharing_path(handbook)
    follow_redirect!
    assert_select "li", text: /Eddie Editor \(you\)/

    post page_shares_path(handbook), params: { member_id: members(:viewer).id, level: "view" }
    follow_redirect!
    assert_select ".flash", text: "Vera Viewer can view Handbook."
    share = handbook.shares.find_by!(member: members(:viewer))

    patch page_share_path(handbook, share), params: { level: "edit" }
    assert_equal "edit", share.reload.level

    own = handbook.shares.find_by!(member: members(:editor))
    delete page_share_path(handbook, own)
    follow_redirect!
    assert_select ".flash--alert", text: "You cannot change your own access. Another member who can edit this page can."

    delete page_share_path(handbook, share)
    assert_not handbook.shares.exists?(member: members(:viewer))

    patch page_sharing_path(handbook), params: { restricted: "0" }
    assert_not handbook.reload.restricted?
  end

  test "the share page of a page that follows another says where its sharing comes from" do
    sign_in_as members(:owner)
    get page_sharing_path(pages(:drawings))
    assert_select "p", text: /Restricted by Projects/
    assert_select "a[href='#{page_sharing_path(@projects)}']", text: "Projects"
    assert_select "button", text: "Give this page its own list"
    assert_select "form[action='#{page_shares_path(pages(:drawings))}']", count: 0
  end

  test "a body may not refer to a file from a page the member cannot see" do
    secret = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    pages(:plans).update!(body: ActionText::Content.new("<p>Plans</p>").append_attachables([ secret ]))
    handbook = pages(:handbook)
    sign_in_as members(:editor)

    patch page_body_path(handbook), params: { page: { body: body_with(secret), body_version: 0 } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "This page refers to a file you cannot use here. Remove it, or upload the file again, and save.", response.parsed_body["error"]
    assert handbook.reload.body.blank?
    get rails_blob_path(secret)
    assert_response :not_found

    Sharing.new(members(:owner), @projects).add(members(:editor), "view")
    patch page_body_path(handbook), params: { page: { body: body_with(secret), body_version: 0 } }, as: :json
    assert_response :success, "a file on a page they may view is theirs to use"
  end

  test "a body may refer to a file the member uploaded in this session, and not one from another session" do
    sign_in_as members(:editor)
    post rails_direct_uploads_path, params: { blob: { filename: "new.txt", byte_size: 3, checksum: Digest::MD5.base64digest("new"),
      content_type: "text/plain", metadata: { Page::Body::UPLOADED_IN => 0 } } }, as: :json
    mine = ActiveStorage::Blob.find_signed(response.parsed_body["signed_id"])
    upload = response.parsed_body["direct_upload"]
    put URI(upload["url"]).path, params: "new", headers: upload["headers"]
    assert_response :no_content
    other = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.txt", metadata: { Page::Body::UPLOADED_IN => 0 })

    patch page_body_path(pages(:handbook)), params: { page: { body: body_with(other), body_version: 0 } }, as: :json
    assert_response :unprocessable_entity
    patch page_body_path(pages(:handbook)), params: { page: { body: body_with(mine), body_version: 0 } }, as: :json
    assert_response :success
  end

  test "moving a page under a restricted page: refused by drag, said in the dialog, done once confirmed" do
    handbook = pages(:handbook)
    sign_in_as members(:owner)

    patch page_move_path(handbook), params: { parent_id: @projects.id }, as: :json
    assert_response :unprocessable_entity
    assert_match "changes who can see it", response.parsed_body["error"]
    assert_nil handbook.reload.parent_id

    get edit_page_move_path(handbook, within: @projects.id)
    assert_select "#move-sharing-notice", text: /Handbook will follow the sharing of Projects/
    assert_select "form[data-turbo-confirm] input[name='sharing_confirmed']"

    patch page_move_path(handbook), params: { parent_id: @projects.id, sharing_confirmed: "1" }
    assert_redirected_to page_path(handbook)
    assert_equal @projects, handbook.reload.parent
  end

  test "only a member who can edit both the page and the destination can move it" do
    Sharing.new(members(:owner), @projects).add(members(:editor), "view")
    sign_in_as members(:editor)

    patch page_move_path(pages(:handbook)), params: { parent_id: @projects.id, sharing_confirmed: "1" }
    assert_response :not_found
    patch page_move_path(pages(:plans)), params: { parent_id: "", sharing_confirmed: "1" }
    assert_response :not_found
    assert_nil pages(:handbook).reload.parent_id
    assert_equal @projects, pages(:plans).reload.parent
  end

  private
    def body_with(blob)
      ActionText::Content.new("<p>See</p>").append_attachables([ blob ]).to_html
    end
end
