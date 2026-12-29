// The props that `gizzard.gen.ts` types with a name. The server sends them in these shapes.

/** A row of a `{:stream, _}` prop. `__dom_id` identifies it. */
export type StreamRow<Row> = Row & { readonly __dom_id: string };

/** A `{:async, _}` prop. The reason for a failure stays on the server. */
export type Async<Result> =
  | {
      readonly ok: true;
      readonly loading: boolean;
      readonly failed: boolean;
      readonly result: Result;
    }
  | {
      readonly ok: false;
      readonly loading: boolean;
      readonly failed: boolean;
      readonly result: null;
    };

/** A `{:page, _}` prop: an Ash offset or keyset page. */
export type Page<Row> = {
  readonly results: ReadonlyArray<Row>;
  readonly hasMore: boolean;
  readonly count: number | null;
  readonly limit: number | null;
} & (
  | { readonly offset: number | null }
  | { readonly before: string | null; readonly after: string | null }
);

/** What a control holds: its text, the chosen values of one that takes several, or whether a box is ticked. */
export type InputValue = string | boolean | ReadonlyArray<string>;

/** One field of a form, as the server sends it. */
export type LiveFormField = {
  readonly id: string;
  readonly name: string;
  /** Sent only for a field that the user has used. */
  readonly errors: ReadonlyArray<string>;
} & (
  | {
      readonly unavailable?: false;
      /** Empty for a write-only field, which is never sent back. */
      readonly value: InputValue;
      readonly writeOnly?: boolean;
      /** Of a write-only field: whether the server's form still has what the user typed. */
      readonly held?: boolean;
    }
  | {
      /** The user may not see what is stored, so nothing is sent of it, and nothing may be submitted for it. */
      readonly unavailable: true;
      readonly value?: undefined;
    }
);

/** A hidden input that the form's source needs: its name and value. */
export type HiddenInput = ReadonlyArray<string>;

/** One form, or one nested in it, as the server sends it. */
export interface LiveFormNode {
  readonly id: string;
  /** Which record the form is for: a digest, which changes when the form becomes one for another record. */
  readonly key: string;
  readonly name: string;
  readonly hidden: ReadonlyArray<HiddenInput>;
  readonly fields: { readonly [name: string]: LiveFormField | undefined };
  readonly forms: { readonly [name: string]: LiveFormNode | null | undefined };
  /** `null` for a list that the user may not see. */
  readonly lists: { readonly [name: string]: LiveFormList | null | undefined };
}

/** A list of nested forms, with the params that add, remove and reorder its rows. */
export interface LiveFormList {
  readonly name: string;
  readonly errors: ReadonlyArray<string>;
  readonly sort: string;
  readonly drop: string;
  /** The name and value of the param that adds a row. */
  readonly add: HiddenInput;
  /** What `sort` holds: the rows in their new order, or at each row its new place. */
  readonly order: "sequence" | "positions";
  readonly rows: ReadonlyArray<LiveFormNode>;
}

/** A `{:form, _}` prop. Give it to `createForm`. */
export interface LiveForm<Fields> extends LiveFormNode {
  /** The DOM id of the `<form>` beside the island, which every control joins. */
  readonly ref: string;
  readonly valid: boolean;
  /** Never sent: it carries the declared shape to the types of `createForm`. */
  readonly "~shape"?: Fields;
  readonly fields: { readonly [Name in keyof Fields]?: LiveFormField };
  readonly forms: { readonly [Name in keyof Fields]?: LiveFormNode | null };
  readonly lists: { readonly [Name in keyof Fields]?: LiveFormList | null };
}

type Scalar = string | number | boolean | null | undefined;

/** The fields of a form's shape that a control holds, such as `"email"` or `"address.city"`. */
export type FieldPath<Fields> = {
  [Name in keyof Fields & string]: NonNullable<Fields[Name]> extends Scalar | ReadonlyArray<Scalar>
    ? Name
    : NonNullable<Fields[Name]> extends ReadonlyArray<object>
      ? never
      : `${Name}.${FieldPath<NonNullable<Fields[Name]>>}`;
}[keyof Fields & string];

/** The lists of nested forms of a shape, such as `"lines"` or `"address.phones"`. */
export type ListPath<Fields> = {
  [Name in keyof Fields & string]: NonNullable<Fields[Name]> extends ReadonlyArray<infer Item>
    ? Item extends Scalar
      ? never
      : Name
    : NonNullable<Fields[Name]> extends Scalar
      ? never
      : `${Name}.${ListPath<NonNullable<Fields[Name]>>}`;
}[keyof Fields & string];

/** The type that a shape declares at a path. */
export type TypeAt<Fields, Path> = Path extends `${infer Name}.${infer Rest}`
  ? Name extends keyof Fields
    ? TypeAt<NonNullable<Fields[Name]>, Rest>
    : never
  : Path extends keyof Fields
    ? NonNullable<Fields[Path]>
    : never;

/** The shape of one row of the list at a path. */
export type RowAt<Fields, Path> =
  TypeAt<Fields, Path> extends ReadonlyArray<infer Row> ? Row : never;

/** What the control of a field of this declared type holds. */
export type ValueOf<Type> = [Type] extends [boolean]
  ? boolean
  : [Type] extends [ReadonlyArray<unknown>]
    ? ReadonlyArray<string>
    : string;

/** One file that the user chose, as `@uploads` tracks it. */
export interface UploadEntry {
  readonly ref: string;
  readonly client_name: string;
  readonly progress: number;
  readonly errors: ReadonlyArray<string>;
}

/** An `:upload` prop. Give it to `createUpload`. */
export interface Upload {
  readonly ref: string;
  readonly name: string;
  /** The `accept` attribute, or `""` for any file. */
  readonly accept: string;
  readonly max_entries: number;
  readonly max_file_size: number;
  readonly entries: ReadonlyArray<UploadEntry>;
  readonly errors: ReadonlyArray<string>;
}
