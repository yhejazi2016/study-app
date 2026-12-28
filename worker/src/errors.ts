/**
 * A refusal the app can act on. `code` is one of: input, large, person, budget,
 * unreadable, busy. After person and budget the app stops offering new lessons.
 */
export class ApiError extends Error {
  readonly status: number;
  readonly code: string;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}
