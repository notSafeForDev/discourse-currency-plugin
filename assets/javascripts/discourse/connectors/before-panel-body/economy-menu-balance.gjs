import Component from "@glimmer/component";
import { service } from "@ember/service";
import { i18n } from "discourse-i18n";

export default class EconomyMenuBalance extends Component {
  @service currentUser;
  @service siteSettings;

  get message() {
    return i18n("economy.balance", {
      balance: this.currentUser.economy_balance,
      currency: this.siteSettings.economy_currency_name,
    });
  }

  <template>
    {{#if this.siteSettings.economy_enabled}}
      <div class="economy-menu-balance">{{this.message}}</div>
    {{/if}}
  </template>
}
