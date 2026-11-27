export default {
  name: "economy-balance",

  initialize(container) {
    const currentUser = container.lookup("service:current-user");
    if (!currentUser) {
      return;
    }

    container
      .lookup("service:message-bus")
      .subscribe("/economy/balance", (data) => {
        currentUser.set("economy_balance", data.balance);
      });
  },
};
