<script lang="ts">
  import { answerHint, promptTier, tierClass } from "../lib/cardText";
  import { noteFields, type Card } from "../lib/types";

  // A person card (spec 014d): before reveal its prompt (photo or text) and the hint "Name and description?";
  // revealed, photo → name → description, the empty fields left out. A photo that fails shows the placeholder.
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
  const hint = $derived(answerHint(card.answer, card.fields));
</script>

<div class="flex flex-col items-center gap-4 text-center">
  {#each shown as name (name)}
    {@const isPrompt = card.prompt.includes(name)}
    {@const testid = isPrompt ? "study.front" : "study.back"}
    {#if name === "photo"}
      {#if failed}
        <div
          class="aspect-4/5 w-60 rounded-sheet bg-hairline lg:w-75"
          role="img"
          aria-label="Photo unavailable"
          data-testid={testid}
        ></div>
      {:else}
        <div data-testid={testid}>
          <img
            class="aspect-4/5 w-60 rounded-sheet bg-hairline object-cover lg:w-75"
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
          "font-medium tracking-title transition-colors",
          tierClass[promptTier(card.fields.name ?? "")],
          isPrompt && revealed ? "text-ink-receded" : "text-ink",
          !isPrompt && "animate-fade-in",
        ]}
        data-testid={testid}
      >
        {card.fields.name}
      </p>
    {:else}
      <p
        class={[
          "max-w-card text-card-body transition-colors",
          isPrompt && revealed ? "text-ink-receded" : "text-ink",
          !isPrompt && "animate-fade-in",
        ]}
        data-testid={testid}
      >
        {card.fields.description}
      </p>
    {/if}
  {/each}
  {#if !revealed}
    <p class="text-subheadline text-ink-secondary" data-testid="study.answerHint">{hint}</p>
  {/if}
</div>
