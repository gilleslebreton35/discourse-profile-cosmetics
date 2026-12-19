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

function extractPresetKey(val) {
  const str = String(val || "").trim();
  if (!str.startsWith("preset:")) {
    return null;
  }
  const key = str.slice("preset:".length);
  return /^[a-z0-9-]+$/.test(key) ? key : null;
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

function applySlot(card, rawValue, { cssVar, urlClass, presetAttr }) {
  const presetKey = extractPresetKey(rawValue);
  if (presetKey) {
    card.setAttribute(presetAttr, presetKey);
    card.style.removeProperty(cssVar);
    card.classList.remove(urlClass);
  } else if (rawValue && isSafeCssUrl(rawValue)) {
    card.removeAttribute(presetAttr);
    card.style.setProperty(cssVar, `url("${rawValue}")`);
    card.classList.add(urlClass);
  } else {
    card.removeAttribute(presetAttr);
    card.style.removeProperty(cssVar);
    card.classList.remove(urlClass);
  }
}

function applyCosmeticsToCard(card, cosmetics, user) {
  if (!card) {
    return;
  }

  card.classList.add("dpc-discord-layout");

  applySlot(card, cosmetics?.avatar_frame, {
    cssVar: "--dpc-avatar-frame",
    urlClass: "dpc-has-frame",
    presetAttr: "data-dpc-frame-preset",
  });

  applySlot(card, cosmetics?.name_plate, {
    cssVar: "--dpc-name-plate",
    urlClass: "dpc-has-plate",
    presetAttr: "data-dpc-plate-preset",
  });

  applySlot(card, cosmetics?.card_effect, {
    cssVar: "--dpc-card-effect",
    urlClass: "dpc-has-effect",
    presetAttr: "data-dpc-effect-preset",
  });

  // Bannière : priorité au preset ou à l'URL du plugin, sinon repli sur la bannière Discourse native
  const rawBanner = cosmetics?.card_banner || user?.card_background_upload_url || null;
  applySlot(card, rawBanner, {
    cssVar: "--dpc-card-banner",
    urlClass: "dpc-has-banner",
    presetAttr: "data-dpc-banner-preset",
  });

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
    "data-dpc-frame-preset",
    "data-dpc-plate-preset",
    "data-dpc-effect-preset",
    "data-dpc-banner-preset",
  ].forEach((attr) => card.removeAttribute(attr));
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
