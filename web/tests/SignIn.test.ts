// Spec 034 AC 1 and 2 (component side): the sign-in screen's controls, order and spinner.
import { fireEvent, render, screen } from "@testing-library/svelte";
import { describe, expect, it, vi } from "vitest";
import SignIn from "../src/components/SignIn.svelte";

describe("SignIn", () => {
  it("shows the mark, the title, the line, Apple above Google, the error slot and Privacy; nothing else", () => {
    const { container } = render(SignIn, { message: null, onSignIn: vi.fn() });
    expect(container.querySelector("svg")).not.toBeNull();
    expect(screen.getByRole("heading").textContent).toBe("la carte");
    expect(screen.getByText("Sign in to get your deck.")).toBeTruthy();
    const controls = [...container.querySelectorAll("button, a, input")].map((el) => el.getAttribute("data-testid"));
    expect(controls).toEqual(["signIn.apple", "signIn.google", "signIn.privacy"]);
    expect(screen.getByTestId("signIn.privacy").getAttribute("href")).toBe("/privacy");
    expect(screen.getByTestId("signIn.error").textContent).toBe("");
  });

  it("shows a message in the error slot", () => {
    render(SignIn, { message: "This account can't be used yet.", onSignIn: vi.fn() });
    expect(screen.getByTestId("signIn.error").textContent).toBe("This account can't be used yet.");
  });

  it("starts one sign-in, with a spinner in the pressed button and the other disabled", async () => {
    const onSignIn = vi.fn();
    render(SignIn, { message: null, onSignIn });
    await fireEvent.click(screen.getByTestId("signIn.google"));
    await fireEvent.click(screen.getByTestId("signIn.google"));
    expect(onSignIn).toHaveBeenCalledExactlyOnceWith("google");
    expect(screen.getByTestId("signIn.google").getAttribute("aria-busy")).toBe("true");
    expect(screen.getByTestId("signIn.google").querySelector(".animate-spin")).not.toBeNull();
    expect((screen.getByTestId("signIn.apple") as HTMLButtonElement).disabled).toBe(true);
  });

  it("drops the spinner when Back restores the page from the bfcache", async () => {
    render(SignIn, { message: null, onSignIn: vi.fn() });
    await fireEvent.click(screen.getByTestId("signIn.apple"));
    await fireEvent(window, new PageTransitionEvent("pageshow", { persisted: false }));
    expect(screen.getByTestId("signIn.apple").getAttribute("aria-busy")).toBe("true");
    await fireEvent(window, new PageTransitionEvent("pageshow", { persisted: true }));
    expect(screen.getByTestId("signIn.apple").getAttribute("aria-busy")).toBe("false");
    expect((screen.getByTestId("signIn.google") as HTMLButtonElement).disabled).toBe(false);
  });
});
