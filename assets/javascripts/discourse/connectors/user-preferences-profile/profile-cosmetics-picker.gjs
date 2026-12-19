import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";

const eq = (a, b) => a === b;
const not = (v) => !v;

const COLOR_PRESETS = [
  { label: "Émeraude", hex: "#0a1d17" },
  { label: "Nuit bleue", hex: "#0f1526" },
  { label: "Prune", hex: "#1c1026" },
  { label: "Ambre", hex: "#1c160e" },
  { label: "Ardoise", hex: "#111214" },
];

export default class ProfileCosmeticsPicker extends Component {
  @service currentUser;
  @service siteSettings;
  @service router;

  @tracked loading = true;
  @tracked saving = false;
  @tracked savedNotice = false;
  @tracked uploadingCustom = false;
  @tracked uploadingAdmin = false;
  @tracked activeSlot = "card_banner";

  @tracked items = [];
  @tracked metrics = null;
  @tracked allowCustomUrls = true;
  @tracked isStaff = false;

  @tracked selection = {
    card_banner: "",
    avatar_frame: "",
    name_plate: "",
    card_effect: "",
    card_color: "#0a1d17",
    status_text: "",
  };
  @tracked customUrlInput = "";

  // Ajout admin au catalogue
  @tracked adminName = "";
  @tracked adminUrl = "";
  @tracked adminUnlockType = "free";
  @tracked adminUnlockThreshold = 1;
  @tracked addingAdminItem = false;

  colorPresets = COLOR_PRESETS;

  constructor() {
    super(...arguments);
    if (this.canRender) {
      this._loadCatalog();
    }
  }

  get targetUser() {
    return this.args.outletArgs?.model || this.args.model || null;
  }

  get isOwnPreferences() {
    if (!this.currentUser) {
      return false;
    }
    if (this.targetUser) {
      return this.targetUser.id === this.currentUser.id;
    }
    const url = (
      this.router?.currentURL ||
      window.location.pathname ||
      ""
    ).toLowerCase();
    const myUsername = (this.currentUser.username || "").toLowerCase();
    return (
      url.includes("/my/preferences") ||
      url.includes(`/u/${myUsername}/preferences`)
    );
  }

  get canRender() {
    return Boolean(
      this.siteSettings?.profile_cosmetics_enabled && this.isOwnPreferences
    );
  }

  get maxUploadKb() {
    return this.siteSettings?.profile_cosmetics_max_upload_kb || 2048;
  }

  get slotItems() {
    return this.items.filter((item) => item.slot === this.activeSlot);
  }

  get currentSlotValue() {
    return this.selection[this.activeSlot] || "";
  }

  get previewCardColor() {
    const color = this.selection.card_color || "";
    return /^#[0-9a-fA-F]{6}$/.test(color) ? color : "#0a1d17";
  }

  get previewStyle() {
    return `--dpc-preview-bg: ${this.previewCardColor}; background-color: ${this.previewCardColor};`;
  }

  get previewUrls() {
    const byId = Object.fromEntries(this.items.map((i) => [i.id, i.url]));
    const resolve = (val) => {
      if (!val) {
        return null;
      }
      if (val.startsWith("custom:")) {
        return val.slice("custom:".length);
      }
      return byId[val] || null;
    };

    return {
      cardBanner: resolve(this.selection.card_banner),
      avatarFrame: resolve(this.selection.avatar_frame),
      namePlate: resolve(this.selection.name_plate),
      cardEffect: resolve(this.selection.card_effect),
    };
  }

  get userAvatarUrl() {
    const tpl = this.currentUser?.avatar_template || "";
    return tpl.replace("{size}", "120");
  }

  get displayName() {
    return this.currentUser?.name || this.currentUser?.username || "";
  }

  async _loadCatalog() {
    this.loading = true;
    try {
      const data = await ajax("/profile-cosmetics/catalog.json");
      this.items = data.items || [];
      this.metrics = data.metrics || null;
      this.allowCustomUrls = Boolean(data.allow_custom_urls);
      this.isStaff = Boolean(data.is_staff);
      this.selection = {
        card_banner: data.selection?.card_banner || "",
        avatar_frame: data.selection?.avatar_frame || "",
        name_plate: data.selection?.name_plate || "",
        card_effect: data.selection?.card_effect || "",
        card_color: data.selection?.card_color || "#0a1d17",
        status_text: data.selection?.status_text || "",
      };
      this._syncCustomInput();
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.loading = false;
    }
  }

  async _uploadFile(file) {
    const maxBytes = this.maxUploadKb * 1024;
    if (file.size > maxBytes) {
      window.alert(
        `Fichier trop lourd (${Math.round(file.size / 1024)} Ko). Maximum autorisé : ${this.maxUploadKb} Ko.`
      );
      return null;
    }

    const formData = new FormData();
    formData.append("file", file);

    const res = await ajax("/profile-cosmetics/upload.json", {
      type: "POST",
      data: formData,
      processData: false,
      contentType: false,
    });

    return res?.url || null;
  }

  _syncCustomInput() {
    const val = this.selection[this.activeSlot] || "";
    this.customUrlInput = val.startsWith("custom:")
      ? val.slice("custom:".length)
      : "";
  }

  @action
  setSlot(slot) {
    this.activeSlot = slot;
    this._syncCustomInput();
  }

  @action
  selectItem(value) {
    this.selection = { ...this.selection, [this.activeSlot]: value };
    this._syncCustomInput();
    this.savedNotice = false;
  }

  @action
  updateCustomUrl(event) {
    this.customUrlInput = event.target.value;
  }

  @action
  applyCustomUrl() {
    const cleaned = this.customUrlInput.trim();
    const nextVal = cleaned ? `custom:${cleaned}` : "";
    this.selection = { ...this.selection, [this.activeSlot]: nextVal };
    this.savedNotice = false;
  }

  @action
  async uploadCustomFile(event) {
    const file = event.target.files?.[0];
    if (!file || this.uploadingCustom) {
      return;
    }

    this.uploadingCustom = true;
    try {
      const url = await this._uploadFile(file);
      if (url) {
        this.customUrlInput = url;
        this.selection = {
          ...this.selection,
          [this.activeSlot]: `custom:${url}`,
        };
        this.savedNotice = false;
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.uploadingCustom = false;
      event.target.value = "";
    }
  }

  @action
  async uploadAdminFile(event) {
    const file = event.target.files?.[0];
    if (!file || this.uploadingAdmin) {
      return;
    }

    this.uploadingAdmin = true;
    try {
      const url = await this._uploadFile(file);
      if (url) {
        this.adminUrl = url;
        if (!this.adminName.trim()) {
          this.adminName = file.name
            .replace(/\.[^.]+$/, "")
            .replace(/[_-]+/g, " ")
            .trim()
            .slice(0, 60);
        }
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.uploadingAdmin = false;
      event.target.value = "";
    }
  }

  @action
  updateStatusText(event) {
    this.selection = {
      ...this.selection,
      status_text: event.target.value.slice(0, 40),
    };
    this.savedNotice = false;
  }

  @action
  setCardColor(hex) {
    this.selection = { ...this.selection, card_color: hex };
    this.savedNotice = false;
  }

  @action
  onColorInput(event) {
    this.setCardColor(event.target.value);
  }

  @action
  async saveSelection() {
    this.saving = true;
    this.savedNotice = false;
    try {
      await ajax("/profile-cosmetics/selection.json", {
        type: "PUT",
        data: this.selection,
      });
      this.savedNotice = true;
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.saving = false;
    }
  }

  @action
  updateAdminField(field, event) {
    this[field] = event.target.value;
  }

  @action
  async addAdminItem(event) {
    event?.preventDefault?.();
    if (this.addingAdminItem) {
      return;
    }
    const name = this.adminName.trim();
    const url = this.adminUrl.trim();
    if (!name || !url) {
      window.alert("Indiquez un nom et importez un fichier (ou collez une URL).");
      return;
    }
    this.addingAdminItem = true;
    try {
      await ajax("/profile-cosmetics/admin/items.json", {
        type: "POST",
        data: {
          slot: this.activeSlot,
          name,
          url,
          unlock_type: this.adminUnlockType,
          unlock_threshold: parseInt(this.adminUnlockThreshold, 10) || 0,
        },
      });
      this.adminName = "";
      this.adminUrl = "";
      await this._loadCatalog();
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.addingAdminItem = false;
    }
  }

  @action
  async deleteAdminItem(itemId, event) {
    event.stopPropagation();
    if (!window.confirm("Supprimer ce cosmétique du catalogue ?")) {
      return;
    }
    try {
      await ajax(`/profile-cosmetics/admin/items/${itemId}.json`, {
        type: "DELETE",
      });
      await this._loadCatalog();
    } catch (e) {
      popupAjaxError(e);
    }
  }

  <template>
    {{#if this.canRender}}
      <section class="dpc-picker-box">
        <div class="dpc-picker-header">
          <div>
            <h3>✨ Personnalisation de la carte profil</h3>
            {{#if this.metrics}}
              <p class="dpc-metrics-line">
                Votre progression :
                <strong>👑 {{this.metrics.records}} records</strong> •
                <strong>🏆 {{this.metrics.victories}} victoires</strong> •
                <strong>🎲 {{this.metrics.games_played}} parties</strong>
              </p>
            {{/if}}
          </div>

          <button
            type="button"
            class="btn btn-primary"
            disabled={{this.saving}}
            {{on "click" this.saveSelection}}
          >
            {{if this.saving "Enregistrement..." "Enregistrer mes effets"}}
          </button>
        </div>

        {{#if this.savedNotice}}
          <p class="dpc-saved-notice">
            ✓ Effets enregistrés ! Rechargez la page (Ctrl + F5) pour voir votre nouvelle carte.
          </p>
        {{/if}}

        <div class="dpc-layout">
          {{! APERÇU EN DIRECT FIDÈLE AU RENDU FINAL }}
          <div class="dpc-preview-card" style={{this.previewStyle}}>
            {{#if this.previewUrls.cardEffect}}
              <img
                src={{this.previewUrls.cardEffect}}
                alt=""
                class="dpc-preview-effect"
              />
            {{/if}}

            <div class="dpc-preview-banner">
              {{#if this.previewUrls.cardBanner}}
                <img
                  src={{this.previewUrls.cardBanner}}
                  alt=""
                  class="dpc-preview-banner-img"
                />
              {{/if}}
            </div>

            <div class="dpc-preview-body">
              <div class="dpc-preview-top-row">
                <div class="dpc-preview-avatar-wrap">
                  <img
                    src={{this.userAvatarUrl}}
                    alt={{this.currentUser.username}}
                    class="dpc-preview-avatar"
                  />
                  {{#if this.previewUrls.avatarFrame}}
                    <img
                      src={{this.previewUrls.avatarFrame}}
                      alt=""
                      class="dpc-preview-frame"
                    />
                  {{/if}}
                  <span class="dpc-preview-online-dot"></span>
                </div>

                {{#if this.selection.status_text}}
                  <div class="dpc-preview-bubble">
                    <span>{{this.selection.status_text}}</span>
                  </div>
                {{/if}}
              </div>

              <div class="dpc-preview-name-wrap">
                {{#if this.previewUrls.namePlate}}
                  <span class="dpc-preview-name dpc-has-plate">
                    <img
                      src={{this.previewUrls.namePlate}}
                      alt=""
                      class="dpc-preview-plate-bg"
                    />
                    <span class="dpc-preview-name-text">
                      {{this.displayName}}
                    </span>
                  </span>
                {{else}}
                  <span class="dpc-preview-name">
                    {{this.displayName}}
                  </span>
                {{/if}}
              </div>

              <div class="dpc-preview-handle-row">
                <span class="dpc-preview-handle">{{this.currentUser.username}}</span>
                <span class="dpc-preview-tag">🎲 Membre</span>
              </div>

              {{#if this.metrics}}
                <div class="dpc-preview-stats">
                  <strong>{{this.metrics.records}}</strong> records ·
                  <strong>{{this.metrics.victories}}</strong> victoires ·
                  <strong>{{this.metrics.games_played}}</strong> parties
                </div>
              {{/if}}
            </div>
          </div>

          {{! RÉGLAGES ET GALERIE }}
          <div class="dpc-selector">
            <div class="dpc-extra-controls">
              <label class="dpc-field">
                <span>💬 Bulle de statut (optionnel, 40 car. max)</span>
                <input
                  type="text"
                  maxlength="40"
                  class="dpc-input"
                  placeholder="Ex : Dispo pour une partie ce soir !"
                  value={{this.selection.status_text}}
                  {{on "input" this.updateStatusText}}
                />
              </label>

              <div class="dpc-field">
                <span>🎨 Couleur de la carte</span>
                <div class="dpc-color-row">
                  <input
                    type="color"
                    class="dpc-color-picker"
                    value={{this.previewCardColor}}
                    {{on "input" this.onColorInput}}
                  />
                  {{#each this.colorPresets key="hex" as |preset|}}
                    <button
                      type="button"
                      class="dpc-color-swatch {{if (eq this.previewCardColor preset.hex) 'is-active'}}"
                      style="background-color: {{preset.hex}};"
                      title={{preset.label}}
                      {{on "click" (fn this.setCardColor preset.hex)}}
                    ></button>
                  {{/each}}
                </div>
              </div>
            </div>

            <div class="dpc-slot-tabs">
              <button
                type="button"
                class="dpc-slot-tab {{if (eq this.activeSlot 'card_banner') 'is-active'}}"
                {{on "click" (fn this.setSlot "card_banner")}}
              >
                🖼️ Bannière
              </button>
              <button
                type="button"
                class="dpc-slot-tab {{if (eq this.activeSlot 'avatar_frame') 'is-active'}}"
                {{on "click" (fn this.setSlot "avatar_frame")}}
              >
                🔥 Cadre avatar
              </button>
              <button
                type="button"
                class="dpc-slot-tab {{if (eq this.activeSlot 'name_plate') 'is-active'}}"
                {{on "click" (fn this.setSlot "name_plate")}}
              >
                🏷️ Plaque pseudo
              </button>
              <button
                type="button"
                class="dpc-slot-tab {{if (eq this.activeSlot 'card_effect') 'is-active'}}"
                {{on "click" (fn this.setSlot "card_effect")}}
              >
                ✨ Effet carte
              </button>
            </div>

            {{#if this.loading}}
              <p>Chargement du catalogue...</p>
            {{else}}
              <div class="dpc-items-grid">
                <button
                  type="button"
                  class="dpc-item-card {{if (eq this.currentSlotValue '') 'is-selected'}}"
                  {{on "click" (fn this.selectItem "")}}
                >
                  <span class="dpc-item-none">Aucun</span>
                </button>

                {{#each this.slotItems key="id" as |item|}}
                  <div
                    class="dpc-item-card {{if (eq this.currentSlotValue item.id) 'is-selected'}} {{if (not item.unlocked) 'is-locked'}}"
                  >
                    <button
                      type="button"
                      class="dpc-item-select-btn"
                      disabled={{not item.unlocked}}
                      {{on "click" (fn this.selectItem item.id)}}
                    >
                      <img src={{item.url}} alt={{item.name}} class="dpc-item-thumb" />
                      <span class="dpc-item-name">{{item.name}}</span>
                      <span class="dpc-item-badge">
                        {{#if item.unlocked}}
                          ✓ {{item.unlock_label}}
                        {{else}}
                          🔒 {{item.unlock_label}}
                        {{/if}}
                      </span>
                    </button>

                    {{#if this.isStaff}}
                      <button
                        type="button"
                        class="dpc-item-delete"
                        title="Supprimer du catalogue"
                        {{on "click" (fn this.deleteAdminItem item.id)}}
                      >
                        ✕
                      </button>
                    {{/if}}
                  </div>
                {{/each}}
              </div>

              {{#if this.allowCustomUrls}}
                <div class="dpc-custom-url-row">
                  <label class="btn btn-default dpc-upload-btn {{if this.uploadingCustom 'is-disabled'}}">
                    <span>
                      {{if this.uploadingCustom "⏳ Envoi..." "📁 Importer un fichier"}}
                    </span>
                    <input
                      type="file"
                      class="dpc-hidden-file-input"
                      accept=".gif,.webp,.png,.jpg,.jpeg,image/gif,image/webp,image/png,image/jpeg"
                      disabled={{this.uploadingCustom}}
                      {{on "change" this.uploadCustomFile}}
                    />
                  </label>

                  <input
                    type="text"
                    class="dpc-input"
                    placeholder="Ou collez une URL (/uploads/... ou https://...)"
                    value={{this.customUrlInput}}
                    {{on "input" this.updateCustomUrl}}
                  />
                  <button
                    type="button"
                    class="btn btn-default"
                    {{on "click" this.applyCustomUrl}}
                  >
                    Tester
                  </button>
                </div>
                <p class="dpc-upload-hint">
                  GIF, WebP animé, PNG ou JPG (max {{this.maxUploadKb}} Ko). Pensez à cliquer sur « Enregistrer mes effets ».
                </p>
              {{/if}}

              {{#if this.isStaff}}
                <div class="dpc-admin-form">
                  <strong>Admin : ajouter un cosmétique dans cet onglet</strong>
                  <div class="dpc-admin-fields">
                    <input
                      type="text"
                      class="dpc-input"
                      placeholder="Nom (ex : Anneau de feu)"
                      value={{this.adminName}}
                      {{on "input" (fn this.updateAdminField "adminName")}}
                    />

                    <label class="btn btn-default dpc-upload-btn {{if this.uploadingAdmin 'is-disabled'}}">
                      <span>
                        {{if this.uploadingAdmin "⏳ Envoi..." "📁 Importer"}}
                      </span>
                      <input
                        type="file"
                        class="dpc-hidden-file-input"
                        accept=".gif,.webp,.png,.jpg,.jpeg,image/gif,image/webp,image/png,image/jpeg"
                        disabled={{this.uploadingAdmin}}
                        {{on "change" this.uploadAdminFile}}
                      />
                    </label>

                    <input
                      type="text"
                      class="dpc-input"
                      placeholder="URL (/uploads/...)"
                      value={{this.adminUrl}}
                      {{on "input" (fn this.updateAdminField "adminUrl")}}
                    />

                    <select
                      class="dpc-input"
                      value={{this.adminUnlockType}}
                      {{on "change" (fn this.updateAdminField "adminUnlockType")}}
                    >
                      <option value="free" selected={{eq this.adminUnlockType "free"}}>
                        Libre (tous)
                      </option>
                      <option value="games_played" selected={{eq this.adminUnlockType "games_played"}}>
                        Nb de parties
                      </option>
                      <option value="victories" selected={{eq this.adminUnlockType "victories"}}>
                        Nb de victoires
                      </option>
                      <option value="records" selected={{eq this.adminUnlockType "records"}}>
                        Nb de records #1
                      </option>
                      <option value="staff" selected={{eq this.adminUnlockType "staff"}}>
                        Staff uniquement
                      </option>
                    </select>

                    <input
                      type="number"
                      min="0"
                      class="dpc-input dpc-input--num"
                      value={{this.adminUnlockThreshold}}
                      title="Seuil à atteindre"
                      {{on "input" (fn this.updateAdminField "adminUnlockThreshold")}}
                    />

                    <button
                      type="button"
                      class="btn btn-default"
                      disabled={{this.addingAdminItem}}
                      {{on "click" this.addAdminItem}}
                    >
                      + Ajouter
                    </button>
                  </div>
                </div>
              {{/if}}
            {{/if}}
          </div>
        </div>
      </section>
    {{/if}}
  </template>
}
