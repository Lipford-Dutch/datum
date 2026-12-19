# A table's rules (M12): the list with the form to add one, and each rule's
# screen with its settings, its last runs and "Run now on a row". Only for
# members who may edit the table: anyone else gets 404, as for any page
# they may not change. The rules are in Rules::Edit and Rules::Settings;
# this only reads the form. A refused form shows again, with what was
# typed and the sentences, as 422.
class Pages::RulesController < ApplicationController
  include PageAccess

  SETTINGS = %i[ version name trigger watch_field op value date_field offset_days offset_side action set_field set_value notify message url
    allow_private signing_format runs_per_hour ].freeze

  before_action :set_table
  before_action :set_rule, only: %i[ show update destroy ]

  def index
    @rules = Rule.where(table_id: @table.id).includes(:created_by).order(:id).limit(Rules::Edit::MAXIMUM).to_a
    @given = {}
  end

  SHAPE = "A rule is sent as its settings: rule[trigger], rule[action] and the rest.".freeze

  def create
    result = given ? edit.create(given) : Rules::Edit::Result.new(rule: nil, problems: [ SHAPE ])
    if result.ok?
      redirect_to page_rule_path(@table, result.rule), notice: "The rule is on.", flash: secret_flash(result)
    else
      @rules = Rule.where(table_id: @table.id).includes(:created_by).order(:id).limit(Rules::Edit::MAXIMUM).to_a
      @given = given || {}
      @problems = result.problems
      render :index, status: :unprocessable_entity
    end
  end

  def show
    @runs = @rule.runs.includes(:row, :delivery).order(id: :desc).limit(RuleRun::SHOWN).to_a
    @given = nil
  end

  def update
    result = given ? edit.update(@rule, given) : Rules::Edit::Result.new(rule: @rule, problems: [ SHAPE ])
    if result.ok?
      redirect_to page_rule_path(@table, @rule), notice: "The rule is saved and on.", flash: secret_flash(result)
    else
      @runs = @rule.runs.includes(:row, :delivery).order(id: :desc).limit(RuleRun::SHOWN).to_a
      @given = (given || {}).merge("version" => @rule.reload.version) # saving again saves over theirs, knowingly
      @problems = result.problems
      render :show, status: result.conflict ? :conflict : :unprocessable_entity
    end
  end

  def destroy
    edit.destroy(@rule)
    redirect_to page_rules_path(@table), notice: "The rule #{@rule.label(access: access)} is deleted."
  end

  private
    def set_table
      @table = find_table(:edit, params[:page_id])
    end

    def set_rule
      @rule = Rule.find_by!(id: params[:id], table_id: @table.id)
    end

    def edit = Rules::Edit.new(Current.member, @table)

    # The rule's settings as text, or nil when rule is not a set of settings
    # (rule=abc, rule[]=x); a setting sent as a list or an object is left out.
    def given
      return @given_settings if defined?(@given_settings)

      rule = params[:rule]
      @given_settings = rule.is_a?(ActionController::Parameters) ? rule.permit(*SETTINGS).to_h : nil
    end

    # A webhook rule's secret, shown once.
    def secret_flash(result)
      return {} unless result.secret

      header = result.rule.action_settings["signing_format"] == "standard" ? "webhook-signature" : "X-Datum-Signature"
      { link: result.secret, link_button: "Copy secret", link_label: "The secret for this rule's webhook: each delivery is signed with it (#{header})." }
    end
end
