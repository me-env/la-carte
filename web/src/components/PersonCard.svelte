<script lang="ts">
  import { answerHint, promptTier, tierClass } from "../lib/cardText";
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
  {:else}
    <p
      class={[
        "max-w-card card-type text-card-body transition-colors",
        isPrompt && revealed ? "text-ink-receded" : "text-ink",
        !isPrompt && revealed && "animate-fade-in",
      ]}
      data-testid={testid}
    >
      <CardText text={card.fields.description ?? ""} weight="font-normal" />
    </p>
  {/if}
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
      {@render answerHintText("")}
    {/if}
  {/if}
</div>
