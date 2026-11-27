import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

export default {
  name: "economy-topic-cost",

  initialize(container) {
    const currentUser = container.lookup("service:current-user");
    if (!currentUser) {
      return;
    }

    const dialog = container.lookup("service:dialog");
    const siteSettings = container.lookup("service:site-settings");

    // Shows the price and returns true when the user can't afford a topic in the category.
    const blockUnaffordable = (category) => {
      const cost = currentUser.economy_topic_costs?.[category?.id];
      const balance = currentUser.economy_balance;
      if (!cost || cost <= balance) {
        return false;
      }

      dialog.alert(
        i18n("economy.topic_cost", {
          category: category.name,
          cost,
          currency: siteSettings.economy_currency_name,
          balance,
        })
      );
      return true;
    };

    withPluginApi((api) => {
      api.registerBehaviorTransformer(
        "create-topic-button-click",
        ({ next, context }) => {
          if (!blockUnaffordable(context.category)) {
            next();
          }
        }
      );

      api.addComposerSaveErrorCallback(() => {
        const model = container.lookup("service:composer").model;
        return !!model?.creatingTopic && blockUnaffordable(model.category);
      });
    });
  },
};
