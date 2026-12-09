import test from "node:test";
import assert from "node:assert/strict";
import {
  buildCommunityReportFallback,
  buildCommunityReportPrompt,
  categorizeCommunitySafetyReport,
  COMMUNITY_REPORT_CATEGORIES,
  isCommunityReportCategory,
  validateCommunityReportRequest,
} from "../lib/ai/community_report_categorizer.js";

test("valid report returns an approved category, preserves original, and remains unverified", async () => {
  const report = "A streetlight near the park is not working.";
  const result = await categorizeCommunitySafetyReport({ report }, async () => ({ category: "broken_streetlight" }));
  assert.equal(result.originalReport, report);
  assert.equal(result.category, "broken_streetlight");
  assert.equal(result.verificationStatus, "unverified");
  assert.equal(result.requiresModeration, true);
  assert.match(result.shortDescription, /reported|unverified/i);
  assert.equal(result.source, "gemini");
});

test("report validation rejects missing, oversized, control-character, and unexpected data", () => {
  assert.equal(validateCommunityReportRequest(undefined).valid, false);
  assert.equal(validateCommunityReportRequest({ report: "  " }).valid, false);
  assert.equal(validateCommunityReportRequest({ report: "x".repeat(2001) }).valid, false);
  assert.equal(validateCommunityReportRequest({ report: "streetlight\u0000 broken" }).valid, false);
  assert.deepEqual(validateCommunityReportRequest({ report: "A path needs repair.", latitude: 12.9 }).error, "unexpected_fields");
  assert.deepEqual(validateCommunityReportRequest({ report: "A path needs repair.", category: "dangerous_area" }).error, "unexpected_fields");
});

test("prompt masks common personal details and never asks for a safety rating", () => {
  const prompt = buildCommunityReportPrompt("Broken streetlight at 42 King Street. Contact Alice Smith at +1 555 222 3333 or alice@example.com.");
  assert.doesNotMatch(prompt.userContent, /42 King Street|Alice Smith|555 222 3333|alice@example.com/);
  assert.match(prompt.userContent, /redacted/);
  assert.match(prompt.systemInstruction, /Do not assess danger, risk, safety, severity, credibility/);
  assert.doesNotMatch(prompt.systemInstruction, /safety rating/);
});

test("public summary comes from a fixed category template and excludes report PII", async () => {
  const report = "Streetlight is broken outside 42 King Street. Alice Smith phone +1 555 222 3333.";
  const result = await categorizeCommunitySafetyReport({ report }, async () => ({
    category: "broken_streetlight",
    shortDescription: "Alice Smith lives at 42 King Street and says this is dangerous.",
  }));
  assert.equal(result.originalReport, report);
  assert.doesNotMatch(result.shortDescription, /Alice|King Street|555|dangerous/i);
  assert.equal(result.category, "broken_streetlight");
  assert.equal("safetyRating" in result, false);
});

test("AI failure returns deterministic unverified infrastructure fallback", async () => {
  const report = "The public walkway has several broken sections.";
  const result = await categorizeCommunitySafetyReport({ report }, async () => { throw new Error("network"); });
  assert.deepEqual(result, buildCommunityReportFallback(report));
  assert.equal(result.category, "poorly_maintained_walkway");
  assert.equal(result.verificationStatus, "unverified");
  assert.equal(result.source, "fallback");
});

test("invalid AI categories fall back and danger claims do not become danger classifications", async () => {
  const report = "I think this area is dangerous.";
  const result = await categorizeCommunitySafetyReport({ report }, async () => ({ category: "dangerous_area" }));
  assert.equal(result.category, "insufficient_information");
  assert.equal(result.source, "fallback");
  assert.equal(isCommunityReportCategory("dangerous_area"), false);
  assert.equal(COMMUNITY_REPORT_CATEGORIES.includes("insufficient_information"), true);
});

test("closed help locations map to an approved category without claiming confirmation", async () => {
  const result = await categorizeCommunitySafetyReport(
    { report: "The participating help location appears to be closed." },
    async () => ({ category: "closed_participating_help_location" }),
  );
  assert.equal(result.category, "closed_participating_help_location");
  assert.match(result.shortDescription, /may be closed/);
  assert.equal(result.verificationStatus, "unverified");
});
