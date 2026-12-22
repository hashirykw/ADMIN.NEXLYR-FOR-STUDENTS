// Marking guides by syllabus. English and Islamiyat are marked by task type, everything else by subject conventions.
// The level descriptions are in our own words, based on Cambridge's public syllabuses, mark schemes and examiner reports.
// No teacher's handouts, checklists or notes are in this file. Test a subject against teacher-marked answers before relying on it.

export type Task = "composition" | "directed" | "summary" | "short" | "q1" | "part_a" | "part_b" | "whole" | "";
export const TASKS: Record<string, Task[]> = { O1123: ["composition", "directed", "summary", "short"], O2058: ["q1", "part_a", "part_b", "whole"] };

const COMPOSITION = `O Level 1123 composition (Paper 2, Section B) is 25 marks: Content and Structure out of 10 (W1 ideas and features, W2 organisation) plus Style and Accuracy out of 15 (W3 sentences and vocabulary, W5 accuracy). Judge the two parts separately.
Content and Structure:
  L5 9-10: many well-chosen narrative or descriptive features working together, effective throughout; clear, balanced and organised for deliberate effect (a planned opening and ending, controlled pace, a flashback or an echo of the opening).
  L4 7-8: a range of features, mostly effective; mostly clear and balanced, with some deliberate choices.
  L3 5-6: some features, effective in places; reasonably clear, with some organisation and a few deliberate choices.
  L2 3-4: a few ideas or experiences, an adequate response to the task; only sometimes clear, with an attempt at organisation (for example a plain list of events or of things seen).
  L1 1-2: tries to convey thoughts, feelings or imagination; some attempt to structure ideas.
Style and Accuracy:
  L5 13-15: a wide range of well-built sentences, including complex ones; precise, effective vocabulary; highly accurate, including complex punctuation and grammar.
  L4 10-12: a range of accurate sentence structures, some complex; effective vocabulary; accurate, including some complex language, with only occasional slips.
  L3 7-9: most structures accurate, with some complex ones attempted successfully; straightforward but suitable vocabulary; a plain range used correctly.
  L2 4-6: simple structures, mostly accurate but repetitive; simple, repeated vocabulary; accurate only with simple features (errors in tenses, agreement and verb forms are frequent).
  L1 1-3: attempts simple structures; some simple words used correctly.
What the examiners rewarded (1123 Principal Examiner Report, June 2024):
  - Features alone don't earn marks: what counts is how well they bring the writing to life.
  - Narrative: a clear setting, characters with personality, control of time (such as a flashback), a clear climax and a logical, satisfying ending. Stronger stories are carefully structured, often echo the opening at the end, and use correctly punctuated dialogue. Weaker ones are hard to follow, with flat characters, weak openings and endings, or an abrupt ending. A required sentence must appear in the story.
  - Descriptive: stays description (not a story of what the writer did), uses the senses, contrast, precise detail and figurative language. A list of things seen or of what the family did is Level 2 or 3 content. When the title asks for two places or two times, both must be covered.
  - The most common accuracy problems: tenses that shift, comma splices and missing full stops, agreement and articles, homophones (there / their), a lowercase "i", and dialogue punctuation. Frequent basic errors (for example "we was", "leaved", "more better") keep Style and Accuracy in Level 2 however lively the content; a few slips in otherwise controlled, varied writing still allow Level 4.
  - About 350-450 words is expected: a much shorter answer limits the content mark; a much longer one often loses control.`;
const DIRECTED = `O Level 1123 directed writing (Paper 2, Section A) is 25 marks: Reading out of 10 (R3 analyse, evaluate and develop ideas; R5 select relevant information) plus Writing out of 15 (W1-W5). Judge the two parts separately.
Reading:
  L5 9-10: a wide range of relevant ideas from both texts, analysed, evaluated and developed so that every part of the task is fully met.
  L4 7-8: a range of relevant ideas, with some analysis, evaluation and development and a clear focus on the task.
  L3 5-6: enough relevant ideas, some developed, in a reasonably focused response.
  L2 3-4: some relevant ideas, occasionally developed, sometimes focused.
  L1 1-2: tries to identify a few relevant ideas; some focus on the task.
Writing:
  L5 13-15: complex, well-developed content; well organised, bringing ideas from the texts together; a wide range of well-built sentences and precise vocabulary; tone and register right for the audience throughout; highly accurate.
  L4 10-12: developed, effective content; secure organisation combining ideas; a range of structures, some complex; effective vocabulary; mostly appropriate tone; accurate.
  L3 7-9: relevant content with some development; some attempt to organise ideas; mostly accurate structures; straightforward vocabulary; some awareness of audience; generally accurate.
  L2 4-6: straightforward content, occasionally developed; occasional organisation; simple, repetitive structures and vocabulary; a little awareness of audience; accurate only with simple features.
  L1 1-3: simple content; follows the order of the texts; attempts simple structures; limited awareness of audience; some accuracy.
What the examiners rewarded (1123 Principal Examiner Report, June 2024): ideas from BOTH texts (favouring one text, or stretching one idea, is limited); development through personal experience or solutions; evaluation all the way through (is an idea valid, which outweighs which, is a writer biased), not only in the conclusion; the candidate's own words (lifting phrases or sentences from the texts weakens Reading and Writing); the right format, tone and register (no slang such as "wanna", no stray exclamation marks); ideas combined rather than advantages and disadvantages in separate blocks. Common errors: tenses, articles, comma splices, homophones, lowercase "i".`;
const SUMMARY = `O Level 1123 summary (Paper 1) is 20 marks: Content out of 10 (R1 relevant ideas, R5 selecting and using them) plus Writing out of 10 (W2 organisation, W3 own words and structures). No more than 150 words, continuous writing (not notes), own words as far as possible. Judge the two parts separately.
Content:
  L5 9-10: a wide range of relevant ideas, skilfully selected and used.
  L4 7-8: a good range of relevant ideas, carefully selected.
  L3 5-6: a range of relevant ideas; may include some material that isn't needed.
  L2 3-4: some relevant ideas, selected without much discrimination.
  L1 1-2: refers to some ideas, with limited selection.
Writing:
  L5 9-10: clear, fluent and mostly concise; well organised; a range of the candidate's own vocabulary and structures that make the meaning clear.
  L4 7-8: clear, with some concision; organised; largely own words and structures.
  L3 5-6: generally clear; some organisation; mainly own words and structures.
  L2 3-4: can generally be followed; some parts in own words.
  L1 1-2: lacks clarity; may be far too long or very brief; only occasional own words.
How to apply it: credit each relevant idea from the text once (repeats and examples add nothing); notes or bullet points, copied sentences or phrases, and going well over 150 words all lower the Writing mark; spelling and grammar are not marked separately, only as far as they blur the meaning. List in a 'fix' point the main relevant ideas the answer missed.`;
const ENGLISH = `
- For each part choose the level whose description fits best overall, then the mark inside it: the top mark only if the answer fits that level fully.
- List EVERY basic language error in basic_errors ("exact wrong words -> correction"), repeats included: tense, agreement, articles, prepositions, common spellings, run-on sentences, comma splices, capitals, speech punctuation. The list is used to check the language mark. Never list something that is correct.
- criteria[] must hold exactly the two parts of the scheme with their marks, and band names both, e.g. "Content Level 4 (7/10), Style Level 3 (9/15)".
- If the question really asks for a different kind of writing from the one chosen, mark it as what the question asks and say so in general_comment.
- "Dear Sir or Madam" takes "Yours faithfully" and a named person takes "Yours sincerely"; both are correct.`;

const PART_A = `Part (a) of Questions 2 to 5 tests knowledge (AO1) and is out of 10, marked by level:
  Level 4, 8-10: clear, well organised and comprehensive; extensive accurate knowledge that answers this question; points developed in detail, often supported with a relevant Qur'an verse or Hadith.
  Level 3, 5-7: clear and organised; sound, mostly accurate knowledge; points elaborated, but less full or less even.
  Level 2, 3-4: some of the main points, thin or loosely organised; general statements rather than detail.
  Level 1, 1-2: a few points with little connection to the question. 0: nothing creditable.
  Detail means names, dates, places, numbers and events in the right order. A long answer made of general statements stays in Level 2.`;
const PART_B = `Part (b) tests understanding (AO2) and is out of 4:
  3-4: a clear understanding of what is asked, with reasons that are explained; 4 needs developed reasons with a specific example.
  1-2: some understanding, but mostly description; 2 for a valid point with a little explanation, 1 for a vague one. 0: nothing creditable.
  Retelling the history in place of saying why it matters is the usual reason marks are lost. A question that asks for a judgement needs one, with reasons. If it asks about today, the example must come from Muslim life today.`;
const Q1 = `Question 1 carries 4 marks for each passage or Hadith: (a) 2 for the main theme or teaching and (b) 2 for its importance in Muslims' lives. Two answered is out of 8; one answered is out of 4.
  (a) credits a theme or teaching that is explained; a paraphrase of the text is not a theme. (b) credits specific examples of how the teaching is acted on, not a repeat of (a).`;
const ISLAMIYAT = `
- Check every name, date, place, event and attribution against widely accepted accounts taught for this syllabus. Where reliable accounts differ, accept any of them, and never mark down a respectful, accurate answer for following a different accepted school of thought.
- Spelling, grammar and transliteration (Makka or Mecca) are not marked unless the meaning is lost. Leave them out of basic_errors.
- Put every factual slip in basic_errors as "wrong words -> correction".
- In the model answer quote only short, well-known verses or Hadiths you are certain of, with their reference, and use honorifics respectfully. If you are unsure of a reference, leave it out and lower the confidence.`;

// One short note for each core subject: what Cambridge examiners in that subject look for.
const NOTES: Record<string, string> = {
  maths: "Mark with M (method), A (accuracy) and B (independent) marks. A correct answer with no working earns full marks unless the question says to show it. Follow through a wrong value where the method is right. Answers not given exactly should be to 3 significant figures, angles in degrees to 1 decimal place, unless the question says otherwise. Check every line of algebra and arithmetic yourself before you award marks, and name the line where the first mistake happens.",
  physics: "Recompute every calculation. Credit the formula, the substitution and the answer with its unit separately, and carry an error forward once. Definitions need the precise wording of the idea. Explanations need the cause linked to the effect, in order. Reject a unit or a power of ten that is wrong, and expect sensible significant figures.",
  chemistry: "Equations must be balanced, with state symbols when the question asks for them. In calculations credit moles, ratio and answer separately and carry errors forward. Observations are what is seen, not the name of the product. Accept correct alternatives for reagents and conditions. A contradiction cancels the credit for that point.",
  biology: "Mark point by point using correct biological terms. Accept a correct idea in other words, but not a vague term where a precise one exists. Comparisons need both sides. Data questions need figures quoted from the data, with units.",
  computer: "Trace the candidate's algorithm yourself with a small set of values. Accept any clear pseudocode or a listed programming language: mark the logic, not the style. Credit initialisation, loop limits, conditions, input and output separately. Definitions need a technical point, not a restatement of the word.",
  pakistan: "Paper 1 is history: short factual parts credit accurate detail, 'explain' parts credit developed reasons, and the long part needs both sides and a supported judgement. Paper 2 is geography: credit points tied to Pakistan, using the map, graph or photo given. General statements that could describe any country earn little.",
  urdu: "Judge the Urdu itself: content that answers every bullet, a register that fits, then accuracy of spelling, gender and number agreement, verb forms and sentence structure. Quote the candidate's words in Urdu script. Write the explanations in simple English and the model answer in Urdu.",
  business: "Separate knowledge, application, analysis and evaluation. Application means using facts from the case, not just the company's name. Analysis needs a chain: because, so, which leads to. Evaluation needs a judgement that follows from the analysis. A list of unexplained points stays in the lowest level.",
  commerce: "Credit accurate commercial terms and documents, then points applied to the trader or firm in the question. Calculations need working. 'Explain' needs a developed point, 'discuss' needs both sides and a conclusion.",
  accounting: "Mark figure by figure: right account, right side, right label, right amount. Use the own-figure rule, so a total made correctly from an earlier wrong figure still earns its mark. Dates, narratives and headings earn marks where the format asks for them. Do not credit a figure with no label where a label is needed. Check every total yourself.",
  economics: "Separate knowledge, application, analysis and evaluation. A diagram needs labelled axes, curves and equilibrium, and the text must use it. Analysis needs each step of the chain. Evaluation weighs the size, the time period or the assumptions and reaches a judgement.",
  sociology: "Credit sociological concepts, theories and studies used accurately. Common sense with no sociology stays in the lowest level. Longer answers need arguments for and against, both developed, and a conclusion that follows.",
  history: "Reward a precise, supported argument over a narrative. Explanations need causes linked to the outcome. Source answers must use what the source says, its purpose and the candidate's own knowledge. 'How far' needs both sides and a judgement.",
  geography: "Credit located, specific examples and figures from the resource. Processes need steps in sequence. In extended answers a named case study with detail separates the top level from the middle one.",
  literature: "Reward a personal, supported response: short quotations, with comment on how the words, form or structure create the effect. Retelling the story stays in the lower levels.",
};
const NOTE_OF: Record<string, string> = { O4024: "maths", O4037: "maths", O4040: "maths", A9709: "maths", A9231: "maths", O5054: "physics", A9702: "physics", O5070: "chemistry", A9701: "chemistry", O5090: "biology", A9700: "biology", O2210: "computer", A9618: "computer",
  O2059: "pakistan", O3248: "urdu", A9686: "urdu", O7115: "business", A9609: "business", O7100: "commerce", O7707: "accounting", A9706: "accounting", O2281: "economics", A9708: "economics", O2251: "sociology", A9699: "sociology", O2147: "history", A9489: "history", O2217: "geography", A9696: "geography", O2010: "literature", A9695: "literature" };

export function guide(subject: { level: string; code: string } | null, task: Task): string {
  if (!subject) return "";
  const k = subject.level + subject.code;
  if (k === "O1123") return ({ composition: COMPOSITION, directed: DIRECTED, summary: SUMMARY } as Record<string, string>)[task] ? ({ composition: COMPOSITION, directed: DIRECTED, summary: SUMMARY } as Record<string, string>)[task] + ENGLISH
    : "Short comprehension answers: one mark for each distinct idea the question asks for, in the candidate's own words when it says so. Copying a long stretch of the text earns nothing where own words are asked for. Language slips don't lose marks unless the meaning is lost.";
  if (k === "O2058") return (task === "q1" ? Q1 : task === "part_a" ? PART_A : task === "part_b" ? PART_B : PART_A + "\n" + PART_B + "\nA whole question is out of 14: part (a) 10 and part (b) 4. Give each part its own entry in criteria[].") + ISLAMIYAT;
  return NOTES[NOTE_OF[k]] ?? "";
}

/** English only: too many basic errors for the language mark given → bring it down. It never raises a mark. */
export function steady(r: Record<string, any>, k: string, task: Task, typed: string, max: number) {
  if (k !== "O1123" || (task !== "composition" && task !== "directed") || max !== 25) return;
  const words = typed.split(/\s+/).filter(Boolean).length, c = r.criteria, lang = Array.isArray(c) && c.length === 2 ? c.find((x: any) => Number(x.max) === 15) : null, n = Array.isArray(r.basic_errors) ? r.basic_errors.length : 0;
  if (!lang || words < 120) return;
  const rate = (n * 100) / words, cap = rate >= 5 ? 5 : rate >= 4 ? 6 : rate >= 3 ? 7 : rate >= 2 ? 8 : rate >= 1 ? 10 : 15;
  if (Number(lang.awarded) <= cap) return;
  lang.awarded = cap; lang.comment = `${lang.comment} Held at ${cap} because of ${n} basic errors in ${words} words.`;
  const other = c.find((x: any) => x !== lang); r.marks_awarded = Number(other.awarded) + cap; r.band = `${other.name} ${other.awarded}/${other.max}, ${lang.name} ${cap}/15`;
}
