import Component from "@glimmer/component";
import { service } from "@ember/service";
import { i18n } from "discourse-i18n";

export default class EconomyTopicCost extends Component {
  @service currentUser;
  @service siteSettings;

  get cost() {
    const categoryId = this.args.outletArgs.category?.id;
    return categoryId && this.currentUser?.economy_topic_costs?.[categoryId];
  }

  get message() {
    return i18n("economy.topic_cost", {
      category: this.args.outletArgs.category.name,
      cost: this.cost,
      currency: this.siteSettings.economy_currency_name,
      balance: this.currentUser.economy_balance,
    });
  }

  <template>
    {{#if this.cost}}
      <div class="alert alert-info">{{this.message}}</div>
    {{/if}}
  </template>
}
