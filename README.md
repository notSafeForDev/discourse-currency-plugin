# Currency plugin

A Discourse plugin that adds a virtual currency. Users earn it through the official gamification plugin and spend it on creating topics and joining groups. Spending currency doesn't affect gamification points.

Requires Discourse 3.5.0 or later, with the gamification plugin enabled.

## Installation

Add the plugin to your `containers/app.yml`, following the [standard plugin install guide](https://meta.discourse.org/t/install-plugins-on-a-self-hosted-site/19157):

```yaml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/notSafeForDev/discourse-currency-plugin.git
```

Then rebuild the container:

```bash
cd /var/discourse
./launcher rebuild app
```

## Setup

1. Under **/admin/plugins/discourse-currency-plugin/settings**, enable `economy enabled`. Users earn currency from that day on.
2. Optionally, under **Admin > Plugins > Currency plugin**, click **Gamification points to currency**. This gives every user currency equal to the points they earned from gamification. It runs in the background and may take a few minutes on a large site. It can only be done once.

## Giving currency

Under **/admin/plugins/discourse-currency-plugin/settings**, click **Give currency**, then enter a username, an amount (up to 1,000,000) and an optional reason. The reason and the admin who gave the currency are saved with the transaction.

## Earning

Users earn currency for the same actions the gamification plugin gives points for, scored by gamification's own code. What each action earns is set in the `economy rewards` setting, where each entry pairs an action with an amount. Actions that aren't listed earn nothing. by default only a received like earns 1.

Earnings count from the day the currency was enabled. Earnings are updated every hour, so new earnings can take up to an hour to show. Each update recalculates everything since the previous update, so nothing is missed even if an update is late. Changing an amount applies from the next update. Older earnings keep the amount they were earned with. Like gamification, suspended and deactivated users don't earn anything.

## Settings

| Setting | Description |
|---|---|
| `economy enabled` | Turns the economy on. |
| `economy currency name` | The name shown to users. Default `Erobucks`. |
| `economy balance visible to groups` | Groups that can see everyone's balance on their profile. Users can always see their own. Default admins and moderators. |
| `economy topic costs` | What it costs to create a topic in a category (see below). |
| `economy join group costs` | What it costs to join a group (see below). |
| `economy rewards` | What each gamification action earns (see Earning). |

Each topic cost has:

| Field | Description |
|---|---|
| `name` | Optional. Shown as the entry's title in the settings list. |
| `categories` | The categories where creating a topic costs currency. |
| `cost` | The price. |
| `members of` | Only members of these groups pay this price. Empty means everyone. |

Each group cost has:

| Field | Description |
|---|---|
| `name` | Optional. Shown as the entry's title in the settings list. |
| `join groups` | The groups that cost currency to join. |
| `cost` | The price. |
| `members of` | Only members of these groups pay this price. Empty means everyone. |

If several entries match, the first one applies, so put the more specific ones first. For example, to let Regulars join VIP for 50 and everyone else for 100, add the Regulars entry first.

Categories with a topic cost show the price and the user's balance above the topic list and at the top of the composer. Users who can't afford it can't create topics there: clicking **New Topic** shows the price instead of opening the composer, and the category is marked read-only in the composer. Groups with a join cost show the price and the user's balance on the group page, and users who can't afford it are told the same when they click **Join**.

### Notes

- Group costs apply when a user joins a group themselves. Being added by a group owner or admin is free.
- Moving a topic into a category with a cost doesn't charge anything.
- When two accounts are merged, the merged account's currency is added to the account it was merged into.
- Admins do not require currency to post, as Discourse always lets admins post in every category.

## Development

Run the specs from a Discourse development checkout with this plugin in its `plugins` folder:

```bash
LOAD_PLUGINS=1 bin/rspec plugins/discourse-currency-plugin/spec
```

## License

MIT
