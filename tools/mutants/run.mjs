// Plants small bugs in the library, one at a time, and records which tests fail for each. It says whether a test can
// go: only when each bug that it catches is caught by another. It changes files, so run it in a worktree of its own.
//
//   node tools/mutants/run.mjs <browser|elixir> <count> [seed]     appends to tmp/mutants/<group>.jsonl
//   node tools/mutants/run.mjs lost <tests to remove, one per line in a file>
//
// `lost` prints the bugs that only the tests of the file catch. A test is named as the results name it.
import { spawnSync } from "node:child_process";
import {
  appendFileSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { join, resolve } from "node:path";

const here = import.meta.dirname;
const library = resolve(here, "../../gizzard");
const output = resolve(here, "../../tmp/mutants");
const failures = join(output, "failures.txt");
const [, , command, argument, seedText = "1"] = process.argv;

const SLOW = new Set(
  ["mix_project", "installer_shapes", "ssr_release", "ssr_node"].map(
    (name) => `test/gizzard/${name}_test.exs`,
  ),
);
const GROUPS = {
  browser: [
    /^assets\/(?!vite|types|diagnostics).*\.ts$/,
    /^lib\/gizzard\/(wire.*|island|fields|template|events)\.ex$/,
  ],
  elixir: [
    /^lib\/gizzard\/(setup|doctor|ssr)\/.*\.ex$/,
    /^lib\/gizzard\/ssr\.ex$/,
    /^lib\/mix\/.*\.ex$/,
  ],
};

const OPERATORS = [
  [/ === /, " !== "],
  [/ !== /, " === "],
  [/ == /, " != "],
  [/ != /, " == "],
  [/ && /, " || "],
  [/ \|\| /, " && "],
  [/ and /, " or "],
  [/ or /, " and "],
  [/\btrue\b/, "false"],
  [/\bfalse\b/, "true"],
  [/ > /, " >= "],
  [/ < /, " <= "],
  [/ \+ 1\b/, ""],
  [/\bif \((.*)\) \{$/, "if (!($1)) {"],
  [/\bif (?!\()(.*) do$/, "if !($1) do"],
  [/\breturn (?!;)[^;]+;$/, "return undefined as never;"],
  // A statement or a step of a pipeline that does not happen.
  [/^\s+(?!return|const|let|import|export)[\w.]+\(.*\);$/, ""],
  [/^\s+\|> .*[^{([,]$/, ""],
];

function run(program, args, options = {}) {
  return spawnSync(program, args, {
    cwd: library,
    encoding: "utf8",
    maxBuffer: 1 << 28,
    killSignal: "SIGKILL",
    env: { ...process.env, MIX_ENV: "test", ...options.env },
    timeout: options.timeout ?? 300_000,
  });
}

/** Every bug that the operators can plant in a file. Comments, documentation and types are left out. */
function mutants(file) {
  const lines = readFileSync(join(library, file), "utf8").split("\n");
  const found = [];
  let quoted = false;
  let comment = false;
  lines.forEach((line, index) => {
    if (file.endsWith(".ex") && (line.match(/"""/g)?.length ?? 0) % 2 === 1) {
      quoted = !quoted;
      return;
    }
    if (line.trimStart().startsWith("/*")) {
      comment = true;
    }
    const skip = quoted || comment || /^\s*(#|\/\/|\*|@|import|export type|type )/.test(line);
    if (line.includes("*/")) {
      comment = false;
    }
    if (skip) {
      return;
    }
    for (const [pattern, replacement] of OPERATORS) {
      const changed = line.replace(pattern, replacement);
      if (changed !== line) {
        found.push({ file, line: index + 1, before: line.trim(), after: changed.trim(), changed });
      }
    }
  });
  return found;
}

// A small generator, so that a seed always gives the same bugs.
function shuffled(items, seed) {
  let state = seed * 2_654_435_761;
  const random = () => {
    state = (state * 1_664_525 + 1_013_904_223) % 4_294_967_296;
    return state / 4_294_967_296;
  };
  return items
    .map((item) => [random(), item])
    .toSorted(([a], [b]) => a - b)
    .map(([, item]) => item);
}

/** The Elixir tests that fail twice. */
function elixir(files) {
  rmSync(failures, { force: true });
  const formatter = [
    "-r",
    join(here, "failures.ex"),
    "-S",
    "mix",
    "test",
    "--formatter",
    "Mutants.Failures",
  ];
  const env = { MUTANT_FAILURES: failures };
  const first = run("elixir", [...formatter, ...files], { env });
  if (first.error) {
    return { broad: true };
  }
  if (!existsSync(failures)) {
    return { broken: first.stderr.slice(-300) };
  }
  if (readFileSync(failures, "utf8") === "") {
    return { tests: [] };
  }
  rmSync(failures);
  if (run("elixir", [...formatter, "--failed"], { env }).error) {
    return { broad: true };
  }
  return { tests: readFileSync(failures, "utf8").split("\n").filter(Boolean) };
}

/** The browser tests that fail twice. A bug that most tests notice says nothing about any one of them. */
function browser() {
  const report = join(output, "playwright.json");
  rmSync(report, { force: true });
  const result = run(
    "npx",
    [
      "playwright",
      "test",
      "--reporter=json",
      "--retries=1",
      "--global-timeout=170000",
      "--timeout=15000",
    ],
    { env: { PLAYWRIGHT_JSON_OUTPUT_NAME: report }, timeout: 200_000 },
  );
  run("pkill", ["-f", `${library}/test/support/server.exs`]);
  if (result.error || !existsSync(report)) {
    return { broad: true };
  }
  const { suites, errors, stats } = JSON.parse(readFileSync(report, "utf8"));
  if (errors.length > 0 || stats.skipped > 20) {
    return { broad: true };
  }
  const tests = [];
  const visit = (suite, titles) => {
    for (const spec of suite.specs ?? []) {
      if (!spec.ok) {
        tests.push([suite.file, ...titles, spec.title].join(" › "));
      }
    }
    for (const child of suite.suites ?? []) {
      visit(child, [...titles, child.title]);
    }
  };
  for (const suite of suites) {
    visit(suite, []);
  }
  return { tests };
}

function check(group, file) {
  if (file.endsWith(".ts")) {
    const built = run("npm", ["run", "build"]);
    if (built.status !== 0) {
      return { broken: "types" };
    }
    if (run("npm", ["run", "build:test-app"]).status !== 0) {
      return { broken: "bundle" };
    }
  }
  const compiled = run("mix", ["compile"]);
  if (compiled.status !== 0) {
    return { broken: "compile" };
  }
  if (group === "elixir") {
    return elixir([]);
  }

  const quick = readdirSync(join(library, "test/gizzard"))
    .filter((name) => name.endsWith("_test.exs"))
    .map((name) => `test/gizzard/${name}`)
    .filter((name) => !SLOW.has(name));
  const first = elixir(quick);
  if (!first.tests) {
    return first;
  }
  const second = browser();
  return second.tests
    ? { tests: [...first.tests, ...second.tests] }
    : { ...second, elixir: first.tests };
}

function plant(group, count) {
  const files = run("git", ["ls-files", "lib", "assets"]).stdout.split("\n");
  const all = files
    .filter((file) => GROUPS[group].some((pattern) => pattern.test(file)))
    .flatMap(mutants);
  const results = join(output, `${group}.jsonl`);
  const done = new Set(read(group).map(({ id }) => id));

  for (const { changed, ...mutant } of shuffled(all, Number(seedText)).slice(0, count)) {
    const id = `${mutant.file}:${mutant.line} ${mutant.after}`;
    if (done.has(id)) {
      continue;
    }
    const path = join(library, mutant.file);
    const source = readFileSync(path, "utf8");
    const started = Date.now();
    let result;
    try {
      writeFileSync(
        path,
        source
          .split("\n")
          .with(mutant.line - 1, changed)
          .join("\n"),
      );
      result = check(group, mutant.file);
    } finally {
      writeFileSync(path, source);
    }
    const seconds = Math.round((Date.now() - started) / 1000);
    appendFileSync(results, `${JSON.stringify({ id, ...mutant, ...result, seconds })}\n`);
    console.log(`${seconds}s ${result.tests?.length ?? JSON.stringify(result).slice(0, 80)} ${id}`);
  }
}

function read(group) {
  const path = join(output, `${group}.jsonl`);
  if (!existsSync(path)) {
    return [];
  }
  return readFileSync(path, "utf8")
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line));
}

function lost(list) {
  const removed = new Set(readFileSync(list, "utf8").split("\n").filter(Boolean));
  const caught = [...read("browser"), ...read("elixir")].filter(({ tests }) => tests?.length > 0);
  const only = caught.filter(({ tests }) => tests.every((test) => removed.has(test)));
  for (const { id, tests } of only) {
    console.log(`${id}\n    ${tests.join("\n    ")}`);
  }
  console.log(`${only.length} of ${caught.length} bugs would be lost`);
  process.exitCode = only.length === 0 ? 0 : 1;
}

mkdirSync(output, { recursive: true });
if (command === "lost") {
  lost(argument);
} else {
  plant(command, Number(argument));
}
