import Component from "@glimmer/component";
import { service } from "@ember/service";
import { i18n } from "discourse-i18n";

export default class EconomyCardJoinCost extends Component {
  @service siteSettings;

  get group() {
    return this.args.outletArgs.model;
  }

  get message() {
    return i18n("economy.join_cost", {
      cost: this.group.economy_join_cost,
      currency: this.siteSettings.economy_currency_name,
    });
  }

  <template>
    {{#if this.group.economy_join_cost}}
      {{#unless this.group.is_group_user}}
        <span class="economy-join-cost">{{this.message}}</span>
      {{/unless}}
    {{/if}}
  </template>
}
