// Prop values as they cross the wire, and the one place where their text is parsed.

/** A value as JSON carries it. */
export type Json = boolean | number | string | null | Array<Json> | { [key: string]: Json };

/** The props of one island, by name. */
export type Props = { [name: string]: Json };

export function isObject(value: Json | undefined): value is Props {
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

/** The attribute prefix that marks a prop on the host. */
export const PROP_PREFIX = "data-p-";
