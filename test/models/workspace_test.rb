require "test_helper"

class WorkspaceTest < ActiveSupport::TestCase
  UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

  test "Workspace.current generates and preserves a stable UUID instance_id" do
    workspace = Workspace.current
    assert_match UUID_PATTERN, workspace.instance_id

    original = workspace.instance_id
    workspace.update!(week_start: 1)
    assert_equal original, workspace.reload.instance_id
  end
end
