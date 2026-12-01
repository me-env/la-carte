import { mount } from "svelte";
import "./app.css";
import App from "./App.svelte";
import { startAnalytics } from "./lib/analytics";
import { createApi } from "./lib/api";
import { browserLocks, createSession } from "./lib/session";

const fetchFn: typeof fetch = (input, init) => fetch(input, init);
const session = createSession({ fetch: fetchFn, locks: browserLocks() });

mount(App, { target: document.getElementById("app")!, props: { session, api: createApi(fetchFn, session) } });
void startAnalytics(fetchFn);
