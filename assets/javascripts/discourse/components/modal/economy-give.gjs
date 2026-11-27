import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DModal from "discourse/components/d-modal";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

export default class EconomyGive extends Component {
  @service siteSettings;
  @service toasts;

  @action
  async give(data) {
    try {
      const result = await ajax("/admin/plugins/economy/give", {
        type: "POST",
        data,
      });
      this.toasts.success({
        data: {
          message: i18n("economy.admin.give_done", {
            amount: data.amount,
            currency: this.siteSettings.economy_currency_name,
            username: result.username,
            balance: result.balance,
          }),
        },
      });
      this.args.closeModal();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <DModal
      @closeModal={{@closeModal}}
      @title={{i18n "economy.admin.give_title"}}
    >
      <:body>
        <Form @onSubmit={{this.give}} as |form|>
          <form.Field
            @name="username"
            @title={{i18n "economy.admin.username"}}
            @type="input"
            @validation="required"
            as |field|
          >
            <field.Control />
          </form.Field>

          <form.Field
            @name="amount"
            @title={{i18n "economy.admin.amount"}}
            @type="input-number"
            @validation="required|integer|between:1,1000000"
            as |field|
          >
            <field.Control max="1000000" min="1" step="1" />
          </form.Field>

          <form.Field
            @description={{i18n "economy.admin.reason_description"}}
            @name="reason"
            @title={{i18n "economy.admin.reason"}}
            @type="input"
            as |field|
          >
            <field.Control />
          </form.Field>

          <form.Submit class="btn-primary" @label="economy.admin.give" />
        </Form>
      </:body>
    </DModal>
  </template>
}
