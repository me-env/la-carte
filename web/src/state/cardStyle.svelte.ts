// The card font options (spec 041) as one reactive object: App makes it once and shares it through context, so
// Settings changes what Study draws at once, with no reload. Settings writes it; CardFace and PersonCard read it.

import { getContext, setContext } from "svelte";
import {
  applyCardTypeface,
  firstLetterStorageKey,
  storedCardTypeface,
  storedFirstLetter,
  type CardTypeface,
} from "../lib/cardType";

export class CardStyle {
  typeface = $state<CardTypeface>("system");
  firstLetter = $state(false);

  constructor(
    private readonly storage: Pick<Storage, "getItem" | "setItem">,
    private readonly root: HTMLElement,
  ) {
    this.typeface = storedCardTypeface(storage);
    this.firstLetter = storedFirstLetter(storage);
  }

  setTypeface(typeface: CardTypeface) {
    this.typeface = typeface;
    applyCardTypeface(typeface, this.storage, this.root);
  }

  setFirstLetter(on: boolean) {
    this.firstLetter = on;
    this.storage.setItem(firstLetterStorageKey, String(on));
  }
}

/** The context key; tests pass `new Map([[cardStyleKey, style]])` as `render`'s `context`. */
export const cardStyleKey = Symbol("cardStyle");

export function setCardStyle(style: CardStyle) {
  setContext(cardStyleKey, style);
}

/** The app's card style; none (a component rendered alone, in a test) is the default look. */
export function getCardStyle(): CardStyle | undefined {
  return getContext<CardStyle | undefined>(cardStyleKey);
}
