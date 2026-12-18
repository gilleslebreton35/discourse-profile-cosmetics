import Component from "@glimmer/component";
import { modifier } from "ember-modifier";

const ACTIVE_WINDOW_MS = 15 * 60 * 1000;

function isRecentlyActive(user) {
  if (!user?.last_seen_at) {
    return false;
  }
  const ts = Date.parse(user.last_seen_at);
  return Number.isFinite(ts) && Date.now() - ts <= ACTIVE_WINDOW_MS;
}

function getStatusText(cosmetics, user) {
  const custom = (cosmetics?.status_text || "").trim();
  if (custom) {
    return custom;
  }
  const nativeStatus = user?.status?.description;
  return nativeStatus ? String(nativeStatus).trim().slice(0, 40) : "";
}

function isSafeCssUrl(url) {
  const str = String(url || "").trim();
  if (!/^(https?:\/\/|\/uploads\/)/i.test(str)) {
    return false;
  }
  return !/["'()\s\\]/.test(str);
}

function updateOverlay(card, cosmetics, user) {
  let overlay = card.querySelector(":scope > .dpc-card-overlay");
  const statusText = getStatusText(cosmetics, user);
  const active = isRecentlyActive(user);

  if (!statusText && !active) {
    overlay?.remove();
    return;
  }

  if (!overlay) {
    overlay = document.createElement("div");
    overlay.className = "dpc-card-overlay";
    card.appendChild(overlay);
  }

  overlay.innerHTML = "";

  if (active) {
    const dot = document.createElement("span");
    dot.className = "dpc-online-dot";
    dot.title = "Actif récemment";
    overlay.appendChild(dot);
  }

  if (statusText) {
    const bubble = document.createElement("div");
    bubble.className = "dpc-status-bubble";
    const text = document.createElement("span");
    text.className = "dpc-status-bubble-text";
    text.textContent = statusText;
    bubble.appendChild(text);
    overlay.appendChild(bubble);
  }
}

function applyCosmeticsToCard(card, cosmetics, user) {
  if (!card) {
    return;
  }

  card.classList.add("dpc-discord-layout");

  const varMap = {
    avatar_frame: ["--dpc-avatar-frame", "dpc-has-frame"],
    name_plate: ["--dpc-name-plate", "dpc-has-plate"],
    card_effect: ["--dpc-card-effect", "dpc-has-effect"],
  };

  Object.entries(varMap).forEach(([key, [cssVar, className]]) => {
    const url = cosmetics?.[key];
    if (url && isSafeCssUrl(url)) {
      card.style.setProperty(cssVar, `url("${url}")`);
      card.classList.add(className);
    } else {
      card.style.removeProperty(cssVar);
      card.classList.remove(className);
    }
  });

  // Bannière : priorité à dpc_card_banner, sinon repli sur card_background_upload_url natif
  const bannerUrl =
    cosmetics?.card_banner || user?.card_background_upload_url || null;
  if (bannerUrl && isSafeCssUrl(bannerUrl)) {
    card.style.setProperty("--dpc-card-banner", `url("${bannerUrl}")`);
    card.classList.add("dpc-has-banner");
  } else {
    card.style.removeProperty("--dpc-card-banner");
    card.classList.remove("dpc-has-banner");
  }

  // Teinte du corps de la carte
  const color = cosmetics?.card_color;
  if (color && /^#[0-9a-fA-F]{6}$/.test(color)) {
    card.style.setProperty("--dpc-card-bg", color);
    card.classList.add("dpc-has-color");
  } else {
    card.style.removeProperty("--dpc-card-bg");
    card.classList.remove("dpc-has-color");
  }

  updateOverlay(card, cosmetics, user);
}

function clearCosmeticsFromCard(card) {
  if (!card) {
    return;
  }
  card.classList.remove(
    "dpc-discord-layout",
    "dpc-has-frame",
    "dpc-has-plate",
    "dpc-has-effect",
    "dpc-has-banner",
    "dpc-has-color"
  );
  [
    "--dpc-avatar-frame",
    "--dpc-name-plate",
    "--dpc-card-effect",
    "--dpc-card-banner",
    "--dpc-card-bg",
  ].forEach((prop) => card.style.removeProperty(prop));
  card.querySelector(":scope > .dpc-card-overlay")?.remove();
}

export default class ProfileCosmeticsUserCardConnector extends Component {
  get user() {
    return this.args.outletArgs?.user || this.args.user || null;
  }

  get cosmetics() {
    return this.user?.profile_cosmetics || null;
  }

  syncCosmetics = modifier((element, [cosmetics, user]) => {
    const card = element.closest("#user-card, .user-card");
    if (!card) {
      return;
    }

    applyCosmeticsToCard(card, cosmetics, user);

    return () => {
      clearCosmeticsFromCard(card);
    };
  });

  <template>
    <span
      class="dpc-uc-probe"
      hidden
      {{this.syncCosmetics this.cosmetics this.user}}
    ></span>
  </template>
}
