# frozen_string_literal: true

# name: discourse-currency-plugin
# about: A virtual currency earned through gamification and spent on topics and groups
# version: 0.1.0
# authors: notSafeForDev
# url: https://github.com/notSafeForDev/discourse-currency-plugin
# required_version: 3.5.0

enabled_site_setting :economy_enabled

register_asset "stylesheets/economy.scss"
register_svg_icon "coins"
add_admin_route "economy.admin.title", "discourse-currency-plugin", use_new_show_route: true

module ::DiscourseEconomy
  PLUGIN_NAME = "discourse-currency-plugin"
end

after_initialize do
  require_relative "lib/discourse_economy"

  class DiscourseEconomy::AdminController < ::Admin::AdminController
    requires_plugin DiscourseEconomy::PLUGIN_NAME

    def setup
      DiscourseEconomy.setup!
      render json: success_json
    end

    def give
      user = User.find_by_username(params.require(:username))
      raise Discourse::NotFound if user.nil?
      amount = params.require(:amount).to_i
      raise Discourse::InvalidParameters.new(:amount) if amount < 1 || amount > DiscourseEconomy::MAX_GIFT

      description = ["Given by #{current_user.username}", params[:reason].presence].compact.join(": ")
      DiscourseEconomy::Transaction.create!(user_id: user.id, amount:, description:)
      render json: { username: user.username, balance: DiscourseEconomy.balance(user.id) }
    end
  end

  on(:merging_users) { |source_user, target_user| DiscourseEconomy.merge_users(source_user.id, target_user.id) }

  on(:site_setting_changed) do |name, _old_value, new_value|
    if name == :economy_enabled && new_value && SiteSetting.economy_start_date.blank?
      SiteSetting.economy_start_date = Time.zone.today.to_s
    end
  end

  class ::Jobs::EconomyCalculateEarnings < ::Jobs::Scheduled
    every 1.hour

    def execute(_args)
      return if !SiteSetting.economy_enabled || !SiteSetting.discourse_gamification_enabled

      DiscourseEconomy.calculate_earnings_since_last_run
    end
  end

  class ::Jobs::EconomyClonePoints < ::Jobs::Base
    def execute(_args)
      DiscourseEconomy.clone_points!
    end
  end

  Discourse::Application.routes.append do
    post "/admin/plugins/economy/setup" => "discourse_economy/admin#setup", :constraints => AdminConstraint.new
    post "/admin/plugins/economy/give" => "discourse_economy/admin#give", :constraints => AdminConstraint.new
  end

  add_to_serializer(
    :user,
    :economy_balance,
    include_condition: -> do
      scope.user.present? &&
        (scope.user.id == object.id || scope.user.in_any_groups?(SiteSetting.economy_balance_visible_to_groups_map))
    end,
  ) { DiscourseEconomy.balance(object.id) }

  # A page load needs these several times, so they're worked out once per request.
  module DiscourseEconomy::UserExtension
    def economy_balance_for_request
      @economy_balance_for_request ||= DiscourseEconomy.balance(id)
    end

    def economy_topic_costs_for_request
      @economy_topic_costs_for_request ||= DiscourseEconomy.topic_costs_for(self)
    end

    def clear_economy_cache
      @economy_balance_for_request = nil
    end
  end

  User.prepend(DiscourseEconomy::UserExtension)

  # Shown above the topic list of categories where creating a topic costs currency.
  add_to_serializer(:current_user, :economy_topic_costs) { object.economy_topic_costs_for_request }
  add_to_serializer(:current_user, :economy_balance, include_condition: -> { SiteSetting.economy_enabled }) do
    object.economy_balance_for_request
  end

  # Users who can't afford a category's topic cost aren't allowed to create topics there.
  module DiscourseEconomy::CategoryExtension
    def topic_create_allowed(guardian)
      unaffordable_category_ids = DiscourseEconomy.unaffordable_category_ids(guardian.user)
      return super if unaffordable_category_ids.empty?

      super.where.not(id: unaffordable_category_ids)
    end
  end

  Category.singleton_class.prepend(DiscourseEconomy::CategoryExtension)

  on(:before_create_topic) do |topic, _creator|
    cost = DiscourseEconomy.topic_cost(topic)
    DiscourseEconomy.charge!(topic.user, cost, "Created a topic") if cost&.positive?
  end

  module DiscourseEconomy::GroupSelfMembershipExtension
    def join(guardian, group)
      cost = DiscourseEconomy.group_cost(group, guardian.user)
      return super if !cost&.positive?

      DiscourseEconomy.ensure_affordable!(
        guardian.user,
        cost,
        "economy.join_group_cost",
        group: group.full_name.presence || group.name,
      )
      ActiveRecord::Base.transaction do
        joined = super
        DiscourseEconomy.charge!(guardian.user, cost, "Joined #{group.name}") if joined
        joined
      end
    end
  end

  GroupSelfMembership.singleton_class.prepend(DiscourseEconomy::GroupSelfMembershipExtension)

  # Shown on the group cards and group page of groups that cost currency to join.
  %i[basic_group group_show].each do |serializer|
    add_to_serializer(
      serializer,
      :economy_join_cost,
      include_condition: -> { DiscourseEconomy.group_cost(object, scope.user).present? },
    ) { DiscourseEconomy.group_cost(object, scope.user) }
  end

  [GroupsController, PostsController].each do |controller|
    controller.rescue_from(DiscourseEconomy::InsufficientBalance) do |error|
      render_json_error(error.message, status: 422, skip_error_prefix: true)
    end
  end
end
