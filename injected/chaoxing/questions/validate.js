import { classifyQuestion } from "./extract.js";
import { QuestionType } from "./types.js";

/**
 * uXueScript iOS 1.1：回填前的答案自查（最后一道关）。
 *
 * 应用在发给模型时已把题号换成本页别名（page_1、page_2…），收到答案后按同样的规则逐题检查，
 * 不合格的题重问一次（ios/uXueScript/Quiz/AnswerCheck.swift）。这里在填写前再查一遍：
 * 有答案、选项标识属于本题、单选/判断只有一个、多选不重复、填空数量对得上；
 * 不合格就不填，写进日志并按需人工处理。纯函数（无 DOM），便于单元测试。
 */

/**
 * @typedef {import("./extract.js").Question} Question
 * @typedef {{index: string, explanation?: string, content: string}} Answer
 */

/**
 * 题目选项的标识（"A 北京" → "A"，"B" → "B"）。
 * @param {string[]} options
 * @returns {string[]}
 */
export const optionLabels = (options) =>
  (options ?? []).map((option, index) => {
    const match = String(option)
      .trim()
      .match(/^([A-Za-z0-9]{1,2})(?:[\s.、．:：)）]|$)/);
    return match ? match[1].toUpperCase() : String.fromCharCode(65 + index);
  });

/**
 * 检查一道题的答案；合格返回 null，否则返回原因。
 * @param {Question} question
 * @param {Answer | undefined} answer
 * @returns {string | null}
 */
export const checkAnswer = (question, answer) => {
  if (!answer) return "没有返回答案";
  const content = String(answer.content ?? "").trim();
  if (!content) return "答案为空";
  const kind = classifyQuestion(question.kind);
  const labels = optionLabels(question.options);
  switch (kind) {
    case QuestionType.SingleChoice:
    case QuestionType.Judgment: {
      const value = content.toUpperCase();
      if (!labels.length) return /^[A-Z0-9]$/.test(value) ? null : `答案「${content}」不是单个选项标识`;
      if (!labels.includes(value))
        return `答案「${content}」不是本题的一个选项（可选 ${labels.join("/")}）`;
      return null;
    }
    case QuestionType.MultipleChoice: {
      const rest = content.toUpperCase().replace(/[\s,，、;；/|]+/g, "");
      if (!/^[A-Z0-9]+$/.test(rest)) return `多选答案「${content}」含有选项以外的内容`;
      const picked = rest.split("");
      if (new Set(picked).size !== picked.length) return `多选答案「${content}」有重复选项`;
      const invalid = labels.length
        ? picked.filter((label) => !labels.includes(label))
        : [];
      if (invalid.length)
        return `多选答案含本题没有的选项 ${invalid.join("")}（可选 ${labels.join("")}）`;
      return null;
    }
    case QuestionType.Completion: {
      const parts = content.split(";").map((part) => part.trim());
      const expected = question.blank_count ?? 0;
      if (expected > 0 && parts.length !== expected)
        return `填空需要 ${expected} 个答案，收到 ${parts.length} 个`;
      if (!parts.every(Boolean)) return "填空答案里有空项";
      return null;
    }
    default:
      return null;
  }
};

