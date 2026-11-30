# A table's rules (M12): the list with the form to add one, and each rule's
# screen with its settings, its last runs and "Run now on a row". Only for
# members who may edit the table: anyone else gets 404, as for any page
# they may not change. The rules are in Rules::Edit and Rules::Settings;
# this only reads the form. A refused form shows again, with what was
# typed and the sentences, as 422.
class Pages::RulesController < ApplicationController
  include PageAccess

  SETTINGS = %i[ version name trigger watch_field op value date_field offset_days offset_side action set_field set_value notify message url
    allow_private runs_per_hour ].freeze

  before_action :set_table
  before_action :set_rule, only: %i[ show update destroy ]

  def index
    @rules = Rule.where(table_id: @table.id).includes(:created_by).order(:id).limit(Rules::Edit::MAXIMUM).to_a
    @given = {}
  end

  def create
    result = edit.create(given)
    if result.ok?
      redirect_to page_rule_path(@table, result.rule), notice: "The rule is on.", flash: secret_flash(result)
    else
      @rules = Rule.where(table_id: @table.id).includes(:created_by).order(:id).limit(Rules::Edit::MAXIMUM).to_a
      @given = given
      @problems = result.problems
      render :index, status: :unprocessable_entity
    end
  end

  def show
    @runs = @rule.runs.includes(:row, :delivery).order(id: :desc).limit(RuleRun::SHOWN).to_a
    @given = nil
  end

  def update
    result = edit.update(@rule, given)
    if result.ok?
      redirect_to page_rule_path(@table, @rule), notice: "The rule is saved and on.", flash: secret_flash(result)
    else
      @runs = @rule.runs.includes(:row, :delivery).order(id: :desc).limit(RuleRun::SHOWN).to_a
      @given = given.merge("version" => @rule.reload.version) # saving again saves over theirs, knowingly
      @problems = result.problems
      render :show, status: result.conflict ? :conflict : :unprocessable_entity
    end
  end

  def destroy
    edit.destroy(@rule)
    redirect_to page_rules_path(@table), notice: "The rule #{@rule.name} is deleted."
  end

  private
    def set_table
      @table = find_table(:edit, params[:page_id])
    end

    def set_rule
      @rule = Rule.find_by!(id: params[:id], table_id: @table.id)
    end

    def edit = Rules::Edit.new(Current.member, @table)

    def given = params.fetch(:rule, {}).permit(*SETTINGS).to_h

    # A webhook rule's secret, shown once.
    def secret_flash(result)
      return {} unless result.secret

      { link: result.secret, link_button: "Copy secret", link_label: "The secret for this rule's webhook: each delivery is signed with it (X-Datum-Signature)." }
    end
end
