import { Controller } from "@hotwired/stimulus"

const STORAGE_KEY = "datum:theme"

// Switches between System, Light, and Dark themes via data-theme on <html>,
// persisted in localStorage. tokens.css reads [data-theme="light"|"dark"].
export default class extends Controller {
  static targets = [ "option" ]

  connect() {
    this.sync()
  }

  select(event) {
    const value = event.currentTarget.dataset.themeValue
    if (value === "light" || value === "dark") {
      document.documentElement.dataset.theme = value
      try { localStorage.setItem(STORAGE_KEY, value) } catch {}
    } else {
      delete document.documentElement.dataset.theme
      try { localStorage.removeItem(STORAGE_KEY) } catch {}
    }
    this.sync()
  }

  sync() {
    const current = document.documentElement.dataset.theme || "system"
    for (const button of this.optionTargets) {
      const active = button.dataset.themeValue === current
      button.setAttribute("aria-pressed", active ? "true" : "false")
      button.classList.toggle("theme-switcher__option--active", active)
    }
  }
}
