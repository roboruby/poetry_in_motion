import { Controller } from "@hotwired/stimulus"

// The chat panel's suggested prompts: a chip writes its prompt into the
// composer and sends it, through the composer's own controller, so the
// send passes the same gate a typed one does (nothing goes while the
// analyst is answering). The panel also puts the caret in the field when
// it opens with an empty conversation.
export default class extends Controller {
  static values = { composer: { type: String, default: "composer" }, focus: Boolean }

  connect() {
    if (this.focusValue) this.#field?.focus()
  }

  suggest(event) {
    const prompt = event.params.prompt
    const composer = this.#composer

    if (!prompt || !composer) return
    composer.setText(prompt)
    composer.send()
  }

  get #root() {
    return document.getElementById(this.composerValue)
  }

  get #field() {
    return this.#root?.querySelector("textarea")
  }

  get #composer() {
    const root = this.#root

    return root && this.application.getControllerForElementAndIdentifier(root, "poetry--core--composer")
  }
}
