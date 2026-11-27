# frozen_string_literal: true

RSpec.describe DiscourseEconomy do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:category)
  fab!(:group) { Fabricate(:group, public_admission: true) }

  before { SiteSetting.economy_enabled = true }

  def give(amount)
    DiscourseEconomy::Transaction.create!(user_id: user.id, amount:, description: "test")
  end

  def balance
    DiscourseEconomy.balance(user.id)
  end

  describe "earning" do
    it "starts on the day the currency is enabled" do
      expect(DiscourseEconomy.start_date).to eq(Time.zone.today)
    end

    it "earns currency from likes received, using gamification's scoring" do
      liker = Fabricate(:user)
      PostActionCreator.like(liker, Fabricate(:post, user:))
      DiscourseEconomy.calculate_earnings(Time.zone.today)

      expect(balance).to eq(1)
      expect(DiscourseEconomy.balance(liker.id)).to eq(0)
    end

    it "rewards only likes received by default" do
      expect(DiscourseEconomy::EarningValues.score_override_for("like_received")).to eq(1)
      expect(DiscourseEconomy::EarningValues.score_override_for("like_given")).to eq(0)
    end

    it "uses the amount set for each action" do
      SiteSetting.economy_rewards = [{ action: "like_given", amount: 2 }].to_json
      liker = Fabricate(:user)
      PostActionCreator.like(liker, Fabricate(:post, user:))
      DiscourseEconomy.calculate_earnings(Time.zone.today)

      expect(DiscourseEconomy.balance(liker.id)).to eq(2)
    end

    it "doesn't count activity from before the currency was enabled" do
      SiteSetting.economy_start_date = Time.zone.tomorrow.to_s
      PostActionCreator.like(Fabricate(:user), Fabricate(:post, user:))
      DiscourseEconomy.calculate_earnings(Time.zone.today)

      expect(balance).to eq(0)
    end

    it "gives nothing for actions without a reward" do
      expect(DiscourseEconomy::EarningValues.score_override_for("some_future_action")).to eq(0)
    end

    it "sends the new balance to users whose earnings changed" do
      PostActionCreator.like(Fabricate(:user), Fabricate(:post, user:))
      messages = MessageBus.track_publish("/economy/balance") { DiscourseEconomy.calculate_earnings(Time.zone.today) }

      expect(messages.map { [it.user_ids, it.data] }).to contain_exactly([[user.id], { balance: 1 }])
    end

    it "doesn't send anything when no earnings changed" do
      DiscourseEconomy.calculate_earnings(Time.zone.today)
      messages = MessageBus.track_publish("/economy/balance") { DiscourseEconomy.calculate_earnings(Time.zone.today) }

      expect(messages).to be_empty
    end

    it "doesn't give earnings to suspended users" do
      user.update!(suspended_till: 1.day.from_now)
      PostActionCreator.like(Fabricate(:user), Fabricate(:post, user:))
      DiscourseEconomy.calculate_earnings(Time.zone.today)

      expect(balance).to eq(0)
    end

    it "catches up on days missed since the previous run" do
      freeze_time 2.days.ago.change(hour: 23)
      DiscourseEconomy.calculate_earnings_since_last_run
      SiteSetting.economy_start_date = 2.days.ago.to_date.to_s
      PostActionCreator.like(Fabricate(:user), Fabricate(:post, user:))

      freeze_time 2.days.from_now
      DiscourseEconomy.calculate_earnings_since_last_run

      expect(balance).to eq(1)
    end

    it "doesn't count earnings twice when recalculated" do
      PostActionCreator.like(Fabricate(:user), Fabricate(:post, user:))
      2.times { DiscourseEconomy.calculate_earnings(Time.zone.today) }

      expect(balance).to eq(1)
    end
  end

  describe ".setup!" do
    fab!(:source_leaderboard, :gamification_leaderboard)

    it "clones the gamification points earned before the currency was enabled" do
      [[1.day.ago, 7], [Time.zone.now, 3]].each do |date, score|
        DiscourseGamification::GamificationLeaderboardScore.create!(
          leaderboard_id: source_leaderboard.id,
          user_id: user.id,
          date:,
          score:,
        )
      end

      expect(DiscourseEconomy.clone_points!).to eq(1)
      expect(balance).to eq(7)
    end

    it "doesn't give currency to the system account" do
      DiscourseGamification::GamificationLeaderboardScore.create!(
        leaderboard_id: source_leaderboard.id,
        user_id: Discourse::SYSTEM_USER_ID,
        date: 1.day.ago,
        score: 32,
      )

      expect(DiscourseEconomy.clone_points!).to eq(0)
      expect(DiscourseEconomy.balance(Discourse::SYSTEM_USER_ID)).to eq(0)
    end

    it "runs the clone in the background" do
      expect_enqueued_with(job: :economy_clone_points) { DiscourseEconomy.setup! }
    end

    it "can only run once" do
      DiscourseEconomy.setup!

      expect { DiscourseEconomy.setup! }.to raise_error(Discourse::InvalidAccess)
    end
  end

  describe "creating a topic" do
    before { SiteSetting.economy_topic_costs = [{ categories: [category.id], cost: 5 }].to_json }

    def create_topic(category_id: category.id)
      PostCreator.new(
        user,
        title: "A topic about the economy",
        raw: "Spending currency on a topic.",
        category: category_id,
      )
    end

    it "isn't allowed when the user can't afford it" do
      expect(Guardian.new(user).can_create_topic_on_category?(category)).to eq(false)
      expect { create_topic.create }.to raise_error(Discourse::InvalidAccess)
    end

    it "is allowed again once the user can afford it" do
      give(5)

      expect(Guardian.new(user).can_create_topic_on_category?(category)).to eq(true)
    end

    it "is free for admins" do
      admin = Fabricate(:admin)

      expect(DiscourseEconomy.topic_costs_for(admin)).to eq({})
      expect(Guardian.new(admin).can_create_topic_on_category?(category)).to eq(true)
    end

    it "charges the user when they can afford it" do
      give(8)

      expect(create_topic.create).to be_persisted
      expect(balance).to eq(3)
    end

    it "doesn't record anything when the cost is 0" do
      SiteSetting.economy_topic_costs = [{ categories: [category.id], cost: 0 }].to_json

      expect { create_topic.create }.not_to change { DiscourseEconomy::Transaction.count }
    end

    it "is free in other categories" do
      expect(create_topic(category_id: Fabricate(:category).id).create).to be_persisted
    end

    it "only charges members of the chosen groups" do
      SiteSetting.economy_topic_costs = [{ categories: [category.id], cost: 5, members_of: [group.id] }].to_json

      expect(create_topic.create).to be_persisted
    end
  end

  describe "joining a group" do
    before { SiteSetting.economy_join_group_costs = [{ join_groups: [group.id], cost: 3 }].to_json }

    def join
      GroupSelfMembership.join(Guardian.new(user), group)
    end

    it "is blocked when the user can't afford it" do
      expect { join }.to raise_error(DiscourseEconomy::InsufficientBalance)
      expect(group.users).not_to include(user)
    end

    it "tells the user the price without an error prefix", type: :request do
      sign_in(user)
      put "/groups/#{group.id}/join.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t(
          "economy.join_group_cost",
          group: group.name,
          cost: 3,
          currency: SiteSetting.economy_currency_name,
          balance: 0,
        ),
      )
      expect(response.parsed_body["skip_error_prefix"]).to eq(true)
    end

    it "shows the price on the group page", type: :request do
      sign_in(user)
      get "/g/#{group.name}.json"

      expect(response.parsed_body["group"]["economy_join_cost"]).to eq(3)
    end

    it "shows the price on the group cards", type: :request do
      sign_in(user)
      get "/groups.json"

      group_hash = response.parsed_body["groups"].find { |group_hash| group_hash["id"] == group.id }
      expect(group_hash["economy_join_cost"]).to eq(3)
    end

    it "charges the user when they can afford it" do
      give(5)
      join

      expect(group.users).to include(user)
      expect(balance).to eq(2)
    end

    it "doesn't charge users who are already members" do
      group.add(user)
      give(5)

      expect(join).to eq(false)
      expect(balance).to eq(5)
    end
  end

  it "sends the new balance to the user's browser" do
    messages = MessageBus.track_publish("/economy/balance") { give(5) }

    expect(messages.map(&:data)).to contain_exactly({ balance: 5 })
    expect(messages.first.user_ids).to eq([user.id])
  end

  describe "giving currency", type: :request do
    fab!(:admin)

    def give(params)
      post "/admin/plugins/economy/give.json", params:
    end

    it "lets admins give currency with a reason" do
      sign_in(admin)
      give(username: user.username, amount: 25, reason: "Contest winner")

      expect(response.status).to eq(200)
      expect(response.parsed_body["balance"]).to eq(25)
      expect(DiscourseEconomy::Transaction.last.description).to eq("Given by #{admin.username}: Contest winner")
    end

    it "rejects amounts below 1" do
      sign_in(admin)
      give(username: user.username, amount: 0)

      expect(response.status).to eq(400)
      expect(balance).to eq(0)
    end

    it "rejects amounts above the maximum" do
      sign_in(admin)
      give(username: user.username, amount: DiscourseEconomy::MAX_GIFT + 1)

      expect(response.status).to eq(400)
      expect(balance).to eq(0)
    end

    it "isn't available to non-admins" do
      sign_in(Fabricate(:moderator))
      give(username: user.username, amount: 25)

      expect(response.status).to eq(404)
      expect(balance).to eq(0)
    end
  end

  describe "merging users" do
    it "moves the currency to the account it was merged into" do
      target = Fabricate(:user)
      give(5)
      DiscourseEconomy::Earning.create!(user_id: user.id, date: Time.zone.today, amount: 3)
      DiscourseEconomy::Earning.create!(user_id: target.id, date: Time.zone.today, amount: 2)

      DiscourseEvent.trigger(:merging_users, user, target)

      expect(DiscourseEconomy.balance(target.id)).to eq(10)
      expect(balance).to eq(0)
    end
  end

  describe "page loads" do
    it "looks up the balance only once per request" do
      SiteSetting.economy_topic_costs = [{ categories: [category.id], cost: 5 }].to_json
      guardian = Guardian.new(user)

      queries =
        track_sql_queries do
          Site.json_for(guardian)
          CurrentUserSerializer.new(user, scope: guardian, root: false).as_json
        end

      expect(queries.count { it.match?(/economy_(earnings|transactions)/) }).to eq(2)
    end
  end

  describe "profile balance" do
    def serialize_for(viewer)
      UserSerializer.new(user, scope: Guardian.new(viewer), root: false).as_json
    end

    it "is shown to the user" do
      give(4)

      expect(serialize_for(user)[:economy_balance]).to eq(4)
    end

    it "is hidden from other users" do
      expect(serialize_for(Fabricate(:user))).not_to have_key(:economy_balance)
    end

    it "is shown to members of the visible groups" do
      SiteSetting.economy_balance_visible_to_groups = group.id.to_s
      viewer = Fabricate(:user)
      group.add(viewer)

      expect(serialize_for(viewer)[:economy_balance]).to eq(0)
    end
  end
end
