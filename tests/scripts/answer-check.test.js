import { expect, it } from "vitest";
import {
  checkAnswer,
  optionLabels,
} from "@injected/chaoxing/questions/validate.js";

/** @param {string} kind @param {string[]} [options] @param {number} [blanks] */
const q = (kind, options = [], blanks) => ({
  id: "1",
  kind,
  stem: "题干",
  options,
  images: [],
  ...(blanks ? { blank_count: blanks } : {}),
});
/** @param {string} content */
const a = (content) => ({ index: "1", explanation: "", content });

it("reads option labels from the page text", () => {
  expect(optionLabels(["A 北京", "B 上海", "C. 广州", "D、深圳"])).toEqual([
    "A",
    "B",
    "C",
    "D",
  ]);
  expect(optionLabels(["A", "B"])).toEqual(["A", "B"]);
  expect(optionLabels(["北京", "上海"])).toEqual(["A", "B"]);
});

it("accepts a single choice only when it is one of this question's options", () => {
  const single = q("单选题", ["A 北京", "B 上海"]);
  expect(checkAnswer(single, a("B"))).toBeNull();
  expect(checkAnswer(single, a(" b "))).toBeNull();
  expect(checkAnswer(single, a("C"))).toContain("不是本题的一个选项");
  expect(checkAnswer(single, a("AB"))).toContain("不是本题的一个选项");
  expect(checkAnswer(single, a(""))).toBe("答案为空");
  expect(checkAnswer(single, undefined)).toBe("没有返回答案");
});

it("checks judgment answers against the A/B labels", () => {
  const judge = q("判断题", ["A 对", "B 错"]);
  expect(checkAnswer(judge, a("A"))).toBeNull();
  expect(checkAnswer(judge, a("对"))).toContain("不是本题的一个选项");
});

it("checks multiple choice letters, duplicates and stray text", () => {
  const multi = q("多选题", ["A 1", "B 2", "C 3"]);
  expect(checkAnswer(multi, a("AC"))).toBeNull();
  expect(checkAnswer(multi, a("A、C"))).toBeNull();
  expect(checkAnswer(multi, a("AD"))).toContain("本题没有的选项 D");
  expect(checkAnswer(multi, a("AA"))).toContain("重复");
  expect(checkAnswer(multi, a("A 和 C"))).toContain("选项以外");
});

it("checks the number of blanks", () => {
  const blank = q("填空题", [], 2);
  expect(checkAnswer(blank, a("2;4"))).toBeNull();
  expect(checkAnswer(blank, a("2"))).toContain("填空需要 2 个答案，收到 1 个");
  expect(checkAnswer(blank, a("2; "))).toContain("空项");
});

it("only needs a non-empty answer for written questions", () => {
  expect(checkAnswer(q("简答题"), a("一段回答"))).toBeNull();
  expect(checkAnswer(q("简答题"), a("  "))).toBe("答案为空");
});
