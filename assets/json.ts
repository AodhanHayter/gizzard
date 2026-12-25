// Prop values as they cross the wire, and the one place where their text is parsed.

/** A value as JSON carries it. */
export type Json = boolean | number | string | null | Array<Json> | { [key: string]: Json };

/** The payload of an event: the parameters that `handle_event/3` receives. */
export type Payload = { [name: string]: Json };

/** A function prop: `on_<name>`, or a JS command. */
export type Callback = (payload?: Payload) => Promise<Json> | void;

export type PropValue = Json | Callback;

/** The props of one island, by name. */
export type Props = { [name: string]: PropValue };

export function isObject(value: PropValue | undefined): value is Payload {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isJson(value: unknown): value is Json {
  if (value === null || typeof value === "boolean" || typeof value === "string") {
    return true;
  }
  if (typeof value === "number") {
    return Number.isFinite(value);
  }
  return typeof value === "object" && Object.values(value).every(isJson);
}

/** Parses the text of one `data-p-*` attribute. Throws on anything that is not JSON. */
export function parseProp(text: string): Json {
  const value: unknown = JSON.parse(text);
  if (!isJson(value)) {
    throw new Error("not a JSON value");
  }
  return value;
}

/** A stream row as a component receives it: its fields and its DOM id. */
export type Row = Payload & { __dom_id: string };

/** Parses the text of one `data-row` attribute. Throws on anything that is not a JSON object. */
export function parseRow(domId: string, text: string): Row {
  const value = parseProp(text);
  if (!isObject(value)) {
    throw new Error("not a JSON object");
  }
  return { ...value, __dom_id: domId };
}

/** The detail of a `push_<island>` event. */
export function isPush(detail: unknown): detail is { name: string; payload: Json } {
  return (
    typeof detail === "object" &&
    detail !== null &&
    "name" in detail &&
    typeof detail.name === "string" &&
    "payload" in detail &&
    isJson(detail.payload)
  );
}

/**
 * How a host attribute carries a prop: as data, as a JS command, as the name of an event, or as the id of the
 * stream container that holds its rows.
 */
export interface Carried {
  kind: "data" | "command" | "event" | "rows";
  /** The attribute's name without its prefix. */
  name: string;
  /** The prop's name. */
  prop: string;
}

const PREFIXES = [
  { prefix: "data-p-", kind: "data", propPrefix: "" },
  { prefix: "data-j-", kind: "command", propPrefix: "" },
  { prefix: "data-e-", kind: "event", propPrefix: "on_" },
  { prefix: "data-r-", kind: "rows", propPrefix: "" },
] as const;

/** The prop that a host attribute carries, if it carries one. */
export function carried(attribute: string): Carried | undefined {
  const match = PREFIXES.find(({ prefix }) => attribute.startsWith(prefix));
  if (match === undefined) {
    return undefined;
  }
  const name = attribute.slice(match.prefix.length);
  return { kind: match.kind, name, prop: match.propPrefix + name };
}

/** What `data-j-*` holds for a command that was not given. */
export const NO_COMMAND = "null";
