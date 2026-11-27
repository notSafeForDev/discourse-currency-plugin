import { withPluginApi } from "discourse/lib/plugin-api";
import EconomyAdminActions from "../components/economy-admin-actions";

export default {
  name: "economy-admin",

  initialize(container) {
    if (!container.lookup("service:current-user")?.admin) {
      return;
    }

    withPluginApi((api) => {
      api.setAdminPluginIcon("discourse-currency-plugin", "coins");
      api.registerPluginHeaderActionComponent(
        "discourse-currency-plugin",
        EconomyAdminActions
      );
    });
  },
};
