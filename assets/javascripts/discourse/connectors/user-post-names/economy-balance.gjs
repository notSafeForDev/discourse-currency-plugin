import Component from "@glimmer/component";
import { service } from "@ember/service";

export default class EconomyBalance extends Component {
  @service siteSettings;

  get balance() {
    return this.args.outletArgs.model.economy_balance;
  }

  <template>
    {{#if (this.isPresent this.balance)}}
      <div class="economy-balance user-profile-names__secondary">
        {{this.balance}}
        {{this.siteSettings.economy_currency_name}}
      </div>
    {{/if}}
  </template>

  isPresent(value) {
    return value !== undefined && value !== null;
  }
}
