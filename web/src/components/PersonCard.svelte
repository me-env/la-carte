<script lang="ts">
  import {
    answerHint,
    descriptionRuns,
    displayed,
    fitToWidestLine,
    leads,
    lineCount,
    paragraphs,
    personDescription,
    promptTier,
    tierClass,
  } from "../lib/cardText";
  import { getCardStyle } from "../state/cardStyle.svelte";
  import { noteFields, type Card } from "../lib/types";
  import CardText from "./CardText.svelte";

  // A person card (spec 014d): before reveal its prompt (photo or text) and the hint "Name and description?";
  // revealed, photo → name → description, the empty fields left out. A photo that fails shows the placeholder.
  // A photo prompt never moves (017 rule 8): its answer fields are laid out, invisible, under the hint from the start.
  let {
    card,
    revealed,
    onPhotoFailed,
  }: { card: Card; revealed: boolean; onPhotoFailed: (url: string, side: "front" | "back") => void } = $props();

  // CardFace renders this inside {#key card.id}, so `failed` starts over with each card.
  let failed = $state(false);

  const rows = $derived(
    noteFields.person.filter((name) => card.fields[name] && (card.prompt.includes(name) || card.answer.includes(name))),
  );
  const shown = $derived(revealed ? rows : rows.filter((name) => card.prompt.includes(name)));
  const photoPrompt = $derived(card.prompt.includes("photo") && rows.includes("photo"));
  const answers = $derived(rows.filter((name) => !card.prompt.includes(name)));
  const hint = $derived(answerHint(card.answer, card.fields));

  // The description (design-system.md "Line breaking"): as the question, or revealed on a card without a photo
  // (spec 042), 3+ lines lead, balanced (pretty leaves a stub after a joined run), the block centred on its widest
  // line (`fitToWidestLine`); as a caption under a photo, centred and balanced, `max-w-caption` (wider than any
  // photo), the column on a phone (`w-full`; `w-caption max-w-full` would widen the shrink-to-fit column past the
  // screen). Both break only at spaces, no hyphenation (`card-wrap`). A joined run is a short inline
  // `whitespace-nowrap` span (`descriptionRuns`); a word wider than the line still breaks, never clips. Each paragraph
  // is its own block (`paragraphs`): Chromium balances a block only up to its first newline.
  const cardStyle = getCardStyle();
  // A description with a role line and details is shaped from its punctuation instead (spec 063): a centred headline
  // over one line per sentence or "; " item. The measuring and leading below are for an unshaped one only.
  const shape = $derived(personDescription(card.fields.description ?? ""));
  const shapedPrompt = $derived(card.prompt.includes("description") && shape.headline !== null);
  const description = $derived(paragraphs(card.fields.description ?? "").map(descriptionRuns));
  const descriptionCaption = $derived(!card.prompt.includes("description") && rows.includes("photo"));
  let descriptionEl = $state<HTMLElement>();
  let descriptionLines = $state(1);
  const descriptionLeads = $derived(!descriptionCaption && leads(descriptionLines));
  const descriptionClass = $derived(
    descriptionCaption
      ? "w-full max-w-caption text-center text-balance"
      : descriptionLeads
        ? "max-w-card text-left text-balance"
        : "max-w-card text-center text-balance",
  );

  // Not a caption: re-measured when the text, its font (spec 041) or the window changes, as CardFace does.
  $effect(() => {
    void [description, descriptionEl, cardStyle?.typeface, cardStyle?.firstLetter];
    if (descriptionCaption) return;
    const measure = () => {
      if (!descriptionEl) return;
      const height = descriptionEl.getBoundingClientRect().height;
      descriptionLines = lineCount(height, parseFloat(getComputedStyle(descriptionEl).lineHeight));
    };
    measure();
    const observer = new ResizeObserver(measure);
    if (descriptionEl) observer.observe(descriptionEl.parentElement!);
    return () => observer.disconnect();
  });

  // After the classes above apply: a leading description's box is its widest line, so the column centres the block.
  $effect(() => {
    void [description, cardStyle?.typeface, cardStyle?.firstLetter];
    const el = descriptionEl;
    if (!el) return;
    const fit = () => fitToWidestLine(el, descriptionLeads);
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(el.parentElement!);
    return () => observer.disconnect();
  });
</script>

{#snippet row(name: string)}
  {@const isPrompt = card.prompt.includes(name)}
  {@const testid = isPrompt ? "study.front" : revealed ? "study.back" : undefined}
  {#if name === "photo"}
    {#if failed}
      <div
        class="aspect-4/5 photo-fit rounded-sheet bg-hairline"
        role="img"
        aria-label="Photo unavailable"
        data-testid={testid}
      ></div>
    {:else}
      <div data-testid={testid}>
        <img
          class="aspect-4/5 photo-fit rounded-sheet bg-hairline object-cover"
          src={card.fields.photo}
          alt={card.fields.name ? `Photo of ${card.fields.name}` : "Photo"}
          data-testid="study.photo"
          onerror={() => {
            failed = true;
            onPhotoFailed(card.fields.photo ?? "", isPrompt ? "front" : "back");
          }}
        />
      </div>
    {/if}
  {:else if name === "name"}
    <p
      class={[
        "card-type font-medium tracking-title transition-colors",
        tierClass[promptTier(card.fields.name ?? "")],
        isPrompt && revealed ? "text-ink-receded" : "text-ink",
        !isPrompt && revealed && "animate-fade-in",
      ]}
      data-testid={testid}
    >
      <CardText text={card.fields.name ?? ""} weight="font-medium" />
    </p>
  {:else if shape.headline}
    <!-- Screen readers get the writer's own text once (AC 17); the shaped lines are for the eye only. -->
    <div
      class={[
        "w-full max-w-card text-center text-balance wrap-break-word transition-colors",
        isPrompt && revealed ? "text-ink-receded" : "text-ink",
        !isPrompt && revealed && "animate-fade-in",
      ]}
      data-testid={testid}
    >
      <div class="flex flex-col items-center gap-4" aria-hidden="true">
        {@render shapedLine(shape.headline, isPrompt ? "text-card-3" : "text-card-body", isPrompt)}
        {#each shape.details as line, index (index)}
          {@render shapedLine(
            line,
            isPrompt ? "text-card-body max-w-caption" : "text-card-caption max-w-caption",
            false,
          )}
        {/each}
      </div>
      <span class="sr-only">{card.fields.description}</span>
    </div>
  {:else}
    <p
      bind:this={descriptionEl}
      class={[
        "card-type text-card-body wrap-break-word whitespace-pre-line transition-colors",
        descriptionClass,
        isPrompt && revealed ? "text-ink-receded" : "text-ink",
        !isPrompt && revealed && "animate-fade-in",
      ]}
      data-testid={testid}
    >
      {#each description as runs, p (p)}<span class="block">
          {#each runs as run, index (index)}{#if run.joined}<span class="whitespace-nowrap">
                <CardText text={run.text} weight="font-normal" />
              </span>{:else}<CardText text={run.text} weight="font-normal" />{/if}{/each}
        </span>{/each}
    </p>
  {/if}
{/snippet}

{#snippet shapedLine(line: string, classes: string, medium: boolean)}
  {@const weight = medium ? "font-medium" : "font-normal"}
  <span class={["block card-type", classes, weight]}>
    {#each descriptionRuns(displayed(line)) as run, index (index)}{#if run.joined}<span class="whitespace-nowrap">
          <CardText text={run.text} {weight} />
        </span>{:else}<CardText text={run.text} {weight} />{/if}{/each}
  </span>
{/snippet}

{#snippet answerHintText(classes: string)}
  <p class="{classes} text-subheadline text-ink-secondary" data-testid="study.answerHint">{hint}</p>
{/snippet}

<div class="flex flex-col items-center gap-4 text-center">
  {#if photoPrompt}
    {@render row("photo")}
    <div class="grid justify-items-center *:col-start-1 *:row-start-1">
      <div class={["flex flex-col items-center gap-4", !revealed && "invisible"]} aria-hidden={!revealed}>
        {#each answers as name (name)}
          {@render row(name)}
        {/each}
      </div>
      {#if !revealed}
        {@render answerHintText("self-start")}
      {/if}
    </div>
  {:else}
    {#each shown as name (name)}
      {@render row(name)}
    {/each}
    {#if !revealed}
      <!-- Under a shaped prompt mt-6 plus the parent's gap-4 puts the hint 40 px below (iOS xl, AC 13), so it doesn't read as one more line. -->
      {@render answerHintText(shapedPrompt ? "mt-6" : "")}
    {/if}
  {/if}
</div>
