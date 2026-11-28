import { describe, expect, test } from "vitest";
import { csvEscape } from "./csv";

describe("csvEscape", () => {
  test("ordinary value is returned unchanged", () => {
    expect(csvEscape("hello")).toBe("hello");
  });

  test("value containing a comma is quoted", () => {
    expect(csvEscape("a,b")).toBe('"a,b"');
  });

  test("value containing quotes is quoted and doubled", () => {
    expect(csvEscape('say "hi"')).toBe('"say ""hi"""');
  });

  test("value containing a newline is quoted", () => {
    expect(csvEscape("a\nb")).toBe('"a\nb"');
  });

  test("value containing a carriage return is quoted", () => {
    expect(csvEscape("a\rb")).toBe('"a\rb"');
  });

  test("formula prefix equals is tab-prefixed and quoted", () => {
    expect(csvEscape("=1+2")).toBe('"\t=1+2"');
  });

  test("formula prefix plus is tab-prefixed and quoted", () => {
    expect(csvEscape("+1+2")).toBe('"\t+1+2"');
  });

  test("formula prefix minus is tab-prefixed and quoted", () => {
    expect(csvEscape("-1+2")).toBe('"\t-1+2"');
  });

  test("formula prefix at is tab-prefixed and quoted", () => {
    expect(csvEscape("@1+2")).toBe('"\t@1+2"');
  });

  test("leading whitespace before a formula prefix is still caught", () => {
    expect(csvEscape(" =1+2")).toBe('"\t =1+2"');
  });

  test("leading spaces and tabs before a formula prefix are still caught", () => {
    expect(csvEscape("  \t=1+2")).toBe('"\t  \t=1+2"');
  });

  test("leading control character before a formula prefix is still caught", () => {
    expect(csvEscape("\u0000=1+2")).toBe('"\t\u0000=1+2"');
  });

  test("leading whitespace on a normal value is preserved unquoted", () => {
    expect(csvEscape("  hello")).toBe("  hello");
  });

  test("empty string is returned unchanged", () => {
    expect(csvEscape("")).toBe("");
  });
});
