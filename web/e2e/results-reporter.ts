import { appendFileSync, mkdirSync } from "node:fs";
import { dirname } from "node:path";
import type { FullResult, Reporter, TestCase, TestResult } from "@playwright/test/reporter";

/** Playwright colours its error text: keep the file readable. */
// eslint-disable-next-line no-control-regex
const plain = (text?: string) => text?.replace(/\u001b\[[0-9;]*m/g, "");

/** Appends one JSON line per finished test to $E2E_RESULTS (scripts/web-e2e.sh: <run>/logs/results.jsonl), failures
 *  with their errors. Written as each test ends, unlike the built-in json/junit reporters (end of run only), so a
 *  run killed by a CI step timeout still leaves every failure so far in the uploaded artifact. */
export default class ResultsReporter implements Reporter {
  private readonly file = process.env.E2E_RESULTS;

  onBegin() {
    if (this.file) mkdirSync(dirname(this.file), { recursive: true });
  }

  onTestEnd(test: TestCase, result: TestResult) {
    this.write({
      test: test.titlePath().filter(Boolean).join(" › "),
      location: `${test.location.file.replace(/^.*\/web\//, "")}:${test.location.line}`,
      status: result.status,
      expected: test.expectedStatus,
      retry: result.retry,
      ms: result.duration,
      errors: result.errors.map((error) => ({ message: plain(error.message), stack: plain(error.stack) })),
    });
  }

  onEnd(result: FullResult) {
    this.write({ end: result.status, ms: result.duration });
  }

  private write(line: object) {
    if (this.file) appendFileSync(this.file, JSON.stringify(line) + "\n");
  }
}
