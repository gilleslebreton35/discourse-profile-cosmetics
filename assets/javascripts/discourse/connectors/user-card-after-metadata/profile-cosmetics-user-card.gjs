import Component from "@glimmer/component";
import { modifier } from "ember-modifier";

function applyCosmeticsToCard(card, cosmetics) {
  if (!card) {
    return;
  }

  const map = {
    avatar_frame: ["--dpc-avatar-frame", "dpc-has-frame"],
    name_plate: ["--dpc-name-plate", "dpc-has-plate"],
    card_effect: ["--dpc-card-effect", "dpc-has-effect"],
  };

  Object.entries(map).forEach(([key, [cssVar, className]]) => {
    const url = cosmetics?.[key];
    if (url) {
      card.style.setProperty(cssVar, `url("${url}")`);
      card.classList.add(className);
    } else {
      card.style.removeProperty(cssVar);
      card.classList.remove(className);
    }
  });
}

export default class ProfileCosmeticsUserCardConnector extends Component {
  get user() {
    return this.args.outletArgs?.user || this.args.user || null;
  }

  get cosmetics() {
    return this.user?.profile_cosmetics || null;
  }

  syncCosmetics = modifier((element, [cosmetics]) => {
    const card = element.closest("#user-card, .user-card");
    if (!card) {
      return;
    }

    applyCosmeticsToCard(card, cosmetics);

    return () => {
      applyCosmeticsToCard(card, null);
    };
  });

  <template>
    <span
      class="dpc-uc-probe"
      hidden
      {{this.syncCosmetics this.cosmetics}}
    ></span>
  </template>
}
