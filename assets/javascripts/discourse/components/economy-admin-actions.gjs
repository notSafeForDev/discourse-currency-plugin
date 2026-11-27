import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import EconomyGive from "./modal/economy-give";

export default class EconomyAdminActions extends Component {
  @service dialog;
  @service modal;
  @service siteSettings;

  @action
  showGive() {
    this.modal.show(EconomyGive);
  }

  @action
  confirmSetup() {
    return this.dialog.confirm({
      message: i18n("economy.admin.setup_confirm"),
      didConfirm: () => this.setup(),
    });
  }

  @action
  async setup() {
    try {
      await ajax("/admin/plugins/economy/setup", { type: "POST" });
      this.dialog.alert(i18n("economy.admin.setup_done"));
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <@actions.Primary
      @action={{this.showGive}}
      @icon="coins"
      @label="economy.admin.give"
    />
    {{#if this.siteSettings.economy_points_cloned}}
      <@actions.Default
        @disabled={{true}}
        @icon="check"
        @label="economy.admin.setup_already_done"
      />
    {{else}}
      <@actions.Default
        @action={{this.confirmSetup}}
        @icon="copy"
        @label="economy.admin.setup"
      />
    {{/if}}
  </template>
}
