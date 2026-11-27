# frozen_string_literal: true

module ::DiscourseEconomy
  CLONE_DESCRIPTION = "Cloned from gamification points"
  MAX_GIFT = 1_000_000

  class Transaction < ::ActiveRecord::Base
    self.table_name = "economy_transactions"

    after_commit -> { DiscourseEconomy.publish_balance(user_id) }, on: :create
  end

  class Earning < ::ActiveRecord::Base
    self.table_name = "economy_earnings"
  end

  # Gamification's scorables read the points per action from a leaderboard's score overrides. This
  # stands in for a leaderboard, with the points per action taken from the economy_rewards setting.
  module EarningValues
    # Actions without a reward, including ones gamification adds in the future, earn nothing.
    def self.score_override_for(key)
      rewards_array = JSON.parse(SiteSetting.economy_rewards.presence || "[]")
      rewards_array.find { |reward_hash| reward_hash["action"] == key }&.dig("amount") || 0
    end

    def self.scorable_category_ids
      nil
    end
  end

  # Keeps the balance shown in the user's open browser tabs up to date.
  def self.publish_balance(user_id, balance_integer = balance(user_id))
    MessageBus.publish("/economy/balance", { balance: balance_integer }, user_ids: [user_id])
  end

  # The day the currency was enabled. Earnings count from then on.
  def self.start_date
    SiteSetting.economy_start_date.presence&.to_date
  end

  def self.balance(user_id)
    balances([user_id])[user_id]
  end

  # User id => balance, looked up in one go for many users.
  def self.balances(user_ids)
    earnings = Earning.where(user_id: user_ids)
    earnings = earnings.where("date >= ?", start_date) if start_date
    earned_by_user_id = earnings.group(:user_id).sum(:amount)
    transacted_by_user_id = Transaction.where(user_id: user_ids).group(:user_id).sum(:amount)
    user_ids.index_with { earned_by_user_id.fetch(it, 0) + transacted_by_user_id.fetch(it, 0) }
  end

  # Recalculates from the day of the previous run, so activity is never missed, even when a run is late,
  # skipped, or the previous one happened before midnight.
  def self.calculate_earnings_since_last_run
    started_at = Time.zone.now
    last_run_at = PluginStore.get(PLUGIN_NAME, "earnings_calculated_at")&.then { Time.zone.parse(it) }
    calculate_earnings((last_run_at || started_at).to_date)
    PluginStore.set(PLUGIN_NAME, "earnings_calculated_at", started_at.iso8601)
  end

  # Works out what users earned each day since since_date, using gamification's own scoring.
  def self.calculate_earnings(since_date)
    return if start_date.nil?

    # The hourly and nightly runs both rebuild today's earnings, so only one may run at a time.
    DistributedMutex.synchronize("economy_calculate_earnings", validity: 10.minutes) do
      replace_earnings([since_date, start_date].max)
    end
  end

  def self.replace_earnings(since_date)
    recalculated_earnings = Earning.where("date >= ?", since_date)
    amounts_before = recalculated_earnings.group(:user_id).sum(:amount)
    queries = DiscourseGamification::GamificationLeaderboardScore.scorables_queries(leaderboard: EarningValues)

    # One transaction, so balances never briefly drop while earnings are being replaced.
    Earning.transaction do
      recalculated_earnings.delete_all
      DB.exec(<<~SQL, since: since_date) if queries.present?
        INSERT INTO economy_earnings (user_id, date, amount)
        SELECT source.user_id, source.date::date, SUM(source.points)
        FROM (#{queries}) AS source
        JOIN users AS u ON u.id = source.user_id
        WHERE source.user_id > 0
          AND u.active
          AND (u.suspended_till IS NULL OR u.suspended_till < CURRENT_TIMESTAMP)
        GROUP BY source.user_id, source.date::date
      SQL
    end

    amounts_after = recalculated_earnings.group(:user_id).sum(:amount)
    changed_user_ids = (amounts_before.keys | amounts_after.keys).reject { amounts_before[it] == amounts_after[it] }
    balances(changed_user_ids).each { |user_id, balance_integer| publish_balance(user_id, balance_integer) }
  end

  # Moves a merged account's currency to the account it was merged into.
  def self.merge_users(source_user_id, target_user_id)
    Earning.transaction do
      DB.exec(<<~SQL, source_user_id:, target_user_id:)
        INSERT INTO economy_earnings (user_id, date, amount)
        SELECT :target_user_id, date, amount
        FROM economy_earnings
        WHERE user_id = :source_user_id
        ON CONFLICT (user_id, date) DO UPDATE
        SET amount = economy_earnings.amount + EXCLUDED.amount
      SQL
      Earning.where(user_id: source_user_id).delete_all
      Transaction.where(user_id: source_user_id).update_all(user_id: target_user_id)
    end
  end

  # The cost of the first entry that lists the id and applies to the user, or nil when it's free.
  def self.cost_for(setting_value, ids_key, id, user)
    return if !SiteSetting.economy_enabled || user.nil? || user.bot?

    costs_array = JSON.parse(setting_value.presence || "[]")
    matching_cost_hash =
      costs_array.find do |cost_hash|
        Array(cost_hash[ids_key]).include?(id) &&
          (cost_hash["members_of"].blank? || user.in_any_groups?(cost_hash["members_of"]))
      end
    matching_cost_hash&.dig("cost")
  end

  # Category id => what creating a topic there costs the user. Admins don't pay, because core always
  # lets them post in every category.
  def self.topic_costs_for(user)
    return {} if !SiteSetting.economy_enabled || user.nil? || user.bot? || user.admin?

    costs_array = JSON.parse(SiteSetting.economy_topic_costs.presence || "[]")
    costs_array.each_with_object({}) do |cost_hash, costs_hash|
      next if cost_hash["members_of"].present? && !user.in_any_groups?(cost_hash["members_of"])

      Array(cost_hash["categories"]).each { |category_id| costs_hash[category_id] ||= cost_hash["cost"] }
    end
  end

  def self.unaffordable_category_ids(user)
    return [] if user.nil?

    costs_hash = user.economy_topic_costs_for_request
    return [] if costs_hash.empty?

    balance_integer = user.economy_balance_for_request
    costs_hash.select { |_category_id, cost| cost > balance_integer }.keys
  end

  def self.topic_cost(topic)
    return if topic.archetype == Archetype.private_message

    topic_costs_for(topic.user)[topic.category_id]
  end

  def self.group_cost(group, user)
    cost_for(SiteSetting.economy_join_group_costs, "join_groups", group.id, user)
  end

  # Shown to the user as a plain message rather than an error; see the rescue_from in plugin.rb.
  class InsufficientBalance < StandardError
  end

  def self.ensure_affordable!(user, cost, message_key = "economy.insufficient", **message_params)
    balance_integer = balance(user.id)
    return if balance_integer >= cost

    raise InsufficientBalance,
          I18n.t(
            message_key,
            cost:,
            balance: balance_integer,
            currency: SiteSetting.economy_currency_name,
            **message_params,
          )
  end

  def self.charge!(user, cost, description)
    Transaction.transaction do
      # Locking the user row stops two purchases at once from spending the same currency.
      User.where(id: user.id).lock.pick(:id)
      ensure_affordable!(user, cost)
      Transaction.create!(user_id: user.id, amount: -cost, description:)
    end
    user.clear_economy_cache
  end

  # Starts the one-time clone, which runs in the background because it covers every user.
  def self.setup!
    if SiteSetting.economy_points_cloned
      raise Discourse::InvalidAccess.new(nil, nil, custom_message: "economy.already_cloned")
    end

    SiteSetting.economy_points_cloned = true
    Jobs.enqueue(:economy_clone_points)
  end

  # Gives every user the gamification points they earned before the currency was enabled, in one query.
  # Points from then on are counted as earnings.
  def self.clone_points!
    source_leaderboard = DiscourseGamification::GamificationLeaderboard.order(:id).first
    return 0 if source_leaderboard.nil?

    DB.exec(
      <<~SQL,
      INSERT INTO economy_transactions (user_id, amount, description, created_at)
      SELECT user_id, SUM(score), :description, :now
      FROM gamification_leaderboard_scores
      WHERE leaderboard_id = :leaderboard_id AND user_id > 0 AND date < :start_date
      GROUP BY user_id
      HAVING SUM(score) > 0
    SQL
      leaderboard_id: source_leaderboard.id,
      start_date: start_date || Time.zone.today,
      description: CLONE_DESCRIPTION,
      now: Time.zone.now,
    )
  end
end
