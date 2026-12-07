// What a double-click on the live card does (spec 050 decision 7): no single click edits any more.

export interface CardDoubleClick {
  /** Whether the card was already revealed when this click sequence began. */
  revealedBefore: boolean;
  /** An inline edit is open. */
  editing: boolean;
  /** The double-click landed on revealed, editable text (`data-edit-side`). */
  onEditableText: boolean;
}

/** Edit the text it landed on, open the quick report, or nothing: a double-click that began on the hidden card only
 *  reveals it, and one during an edit is the field's own (word selection). */
export function cardDoubleClick({
  revealedBefore,
  editing,
  onEditableText,
}: CardDoubleClick): "edit" | "report" | null {
  if (!revealedBefore || editing) return null;
  return onEditableText ? "edit" : "report";
}
