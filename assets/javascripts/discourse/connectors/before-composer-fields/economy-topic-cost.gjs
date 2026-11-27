import Component from "@glimmer/component";
import { service } from "@ember/service";
import { i18n } from "discourse-i18n";

export default class EconomyComposerTopicCost extends Component {
  @service currentUser;
  @service siteSettings;

  get model() {
    return this.args.outletArgs.model;
  }

  get cost() {
    if (!this.model?.creatingTopic) {
      return;
    }

    return this.currentUser?.economy_topic_costs?.[this.model.categoryId];
  }

  get message() {
    return i18n("economy.topic_cost", {
      category: this.model.category?.name,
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
