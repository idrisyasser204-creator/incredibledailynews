(() => {
  const $ = (selector) => document.querySelector(selector);
  const catalogue = $("#academy-catalogue");
  if (!catalogue) return;

  const levelSelect = $("#academy-level");
  const curriculumSelect = $("#academy-curriculum");
  const boardSelect = $("#academy-board");
  const sessionInput = $("#academy-session");
  let client = window.IDN_SUPABASE_CLIENT || null;
  let syllabi = [];
  let selectedLesson = null;
  let session = null;

  function escapeHtml(value) {
    return String(value ?? "").replace(/[&<>"']/g, (character) => ({
      "&": "&amp;",
      "<": "&lt;",
      ">": "&gt;",
      '"': "&quot;",
      "'": "&#39;"
    })[character]);
  }

  function verifiedUrl(value) {
    try {
      const url = new URL(value);
      return url.protocol === "https:" ? url.href : null;
    } catch {
      return null;
    }
  }

  function showMessage(message, kind = "info") {
    catalogue.innerHTML = `<p class="academy-status academy-status-${kind}">${escapeHtml(message)}</p>`;
  }

  function showSetupMessage() {
    showMessage("The Academy catalogue will be available when the Supabase project is configured. No lesson, score, or progress is being simulated.");
  }

  function addOptions(select, rows, placeholder, valueKey, labelKey) {
    select.replaceChildren(new Option(placeholder, ""));
    for (const row of rows) {
      select.add(new Option(row[labelKey], row[valueKey]));
    }
  }

  async function fetchBaseCatalogue() {
    const [levelsResult, curriculaResult, boardsResult] = await Promise.all([
      client.from("idn_education_levels").select("id, label").order("sort_order"),
      client.from("idn_curriculum_versions").select("id, label").order("label"),
      client.from("idn_exam_boards").select("id, label").order("label")
    ]);

    const error = levelsResult.error || curriculaResult.error || boardsResult.error;
    if (error) throw error;

    addOptions(levelSelect, levelsResult.data, "Choose a level", "id", "label");
    addOptions(curriculumSelect, curriculaResult.data, "Any curriculum version", "id", "label");
    addOptions(boardSelect, boardsResult.data, "Any examination board", "id", "label");
  }

  function selectedSyllabi() {
    const sessionSearch = sessionInput.value.trim().toLowerCase();
    return syllabi.filter((syllabus) =>
      syllabus.education_level_id === levelSelect.value
      && (!curriculumSelect.value || syllabus.curriculum_version_id === curriculumSelect.value)
      && (!boardSelect.value || syllabus.exam_board_id === boardSelect.value)
      && (!sessionSearch || `${syllabus.syllabus_year || ""} ${syllabus.academic_session || ""}`.toLowerCase().includes(sessionSearch))
    );
  }

  function renderSubjectOptions(matches) {
    const subjects = matches.map((syllabus) => ({
      id: syllabus.id,
      label: `${syllabus.subject.label}${syllabus.syllabus_year ? ` · ${syllabus.syllabus_year}` : ""}${syllabus.academic_session ? ` · ${syllabus.academic_session}` : ""}`
    }));

    if (!matches.length) {
      const isJamb = levelSelect.value === "jamb-utme-preparation";
      showMessage(isJamb
        ? "No JAMB syllabus has passed source verification and editorial review for this selection. The Government/Federalism reference remains an unpublished draft; no official topic coverage is being claimed."
        : "No syllabus has passed source verification and editorial review for this selection. Unverified curriculum material is not shown as a published course.");
      if (isJamb) {
        catalogue.insertAdjacentHTML(
          "beforeend",
          '<p class="academy-source-note">Check the <a href="https://ibass.jamb.gov.ng/" target="_blank" rel="noopener noreferrer">official JAMB IBASS portal</a> for current examination information. The current Government syllabus still needs subject-level verification.</p>'
        );
      }
      return;
    }

    catalogue.innerHTML = `<label class="academy-subject-select">Verified subject and syllabus<select id="academy-subject"></select></label><div id="academy-lessons" aria-live="polite"></div>`;
    const subjectSelect = $("#academy-subject");
    for (const subject of subjects) subjectSelect.add(new Option(subject.label, subject.id));
    subjectSelect.addEventListener("change", () => loadTopics(subjectSelect.value));
    loadTopics(subjectSelect.value);
  }

  async function loadSyllabi() {
    if (!levelSelect.value) {
      showMessage("Choose an education level to browse verified subjects.");
      return;
    }
    showMessage("Loading verified syllabi…");

    const { data, error } = await client.from("idn_syllabi")
      .select("id, education_level_id, curriculum_version_id, exam_board_id, subject_id, syllabus_year, academic_session, source_title, source_url, subject:idn_subjects(label)")
      .eq("education_level_id", levelSelect.value)
      .eq("publication_status", "published")
      .eq("verification_status", "verified");

    if (error) {
      showMessage("The verified syllabus catalogue could not be loaded. Please try again later.", "error");
      return;
    }

    syllabi = data || [];
    renderSubjectOptions(selectedSyllabi());
  }

  async function loadTopics(syllabusId) {
    const container = $("#academy-lessons");
    if (!container) return;
    container.innerHTML = '<p class="academy-status">Loading the published topic sequence…</p>';

    const { data: topics, error } = await client.from("idn_topics")
      .select("id, title, section_label, sort_order")
      .eq("syllabus_id", syllabusId)
      .eq("publication_status", "published")
      .eq("verification_status", "verified")
      .order("sort_order");

    if (error) {
      container.innerHTML = '<p class="academy-status academy-status-error">The topic sequence could not be loaded.</p>';
      return;
    }

    if (!topics.length) {
      container.innerHTML = '<p class="academy-status">This verified syllabus has no published topics yet.</p>';
      return;
    }

    const topicIds = topics.map((topic) => topic.id);
    const { data: lessons, error: lessonError } = await client.from("idn_lessons")
      .select("id, topic_id, title, lesson_number, estimated_minutes, prerequisite_knowledge, learning_objectives, content, video_url, video_transcript, video_status")
      .in("topic_id", topicIds)
      .eq("publication_status", "published")
      .eq("review_status", "approved")
      .order("lesson_number");

    if (lessonError) {
      container.innerHTML = '<p class="academy-status academy-status-error">The lesson catalogue could not be loaded.</p>';
      return;
    }

    const lessonsByTopic = new Map();
    for (const lesson of lessons || []) {
      const list = lessonsByTopic.get(lesson.topic_id) || [];
      list.push(lesson);
      lessonsByTopic.set(lesson.topic_id, list);
    }

    const syllabus = syllabi.find((item) => item.id === syllabusId);
    const sourceUrl = verifiedUrl(syllabus?.source_url);
    const source = sourceUrl
      ? `<p class="academy-source-note">Verified source: <a href="${escapeHtml(sourceUrl)}" target="_blank" rel="noopener noreferrer">${escapeHtml(syllabus.source_title)}</a>${syllabus.syllabus_year ? ` · Syllabus year ${escapeHtml(syllabus.syllabus_year)}` : ""}${syllabus.academic_session ? ` · ${escapeHtml(syllabus.academic_session)}` : ""}</p>`
      : "";
    container.innerHTML = `${source}${topics.map((topic) => {
      const topicLessons = lessonsByTopic.get(topic.id) || [];
      if (!topicLessons.length) return "";
      return `<section class="academy-topic"><span class="eyebrow">${escapeHtml(topic.section_label)}</span><h3>${escapeHtml(topic.title)}</h3><div class="academy-lesson-list">${topicLessons.map((lesson) => `
        <button class="academy-lesson-button" type="button" data-lesson-id="${escapeHtml(lesson.id)}">
          <span>Lesson ${escapeHtml(lesson.lesson_number)} · ${escapeHtml(lesson.title)}</span>
          <small>${escapeHtml(lesson.estimated_minutes)} min</small>
        </button>`).join("")}</div></section>`;
    }).join("") || '<p class="academy-status">No lessons have passed review for this syllabus yet.</p>'}`;

    container.querySelectorAll("[data-lesson-id]").forEach((button) => {
      button.addEventListener("click", () => {
        selectedLesson = lessons.find((lesson) => lesson.id === button.dataset.lessonId);
        renderLesson(container, selectedLesson);
      });
    });
  }

  function renderListSection(title, items, renderItem) {
    if (!Array.isArray(items) || items.length === 0) return "";
    return `<section class="academy-note-section"><h4>${escapeHtml(title)}</h4>${renderItem(items)}</section>`;
  }

  function renderLesson(container, lesson) {
    const content = lesson.content || {};
    const terms = renderListSection("Key terms", content.key_terms, (items) => `<dl>${items.map((item) => `<dt>${escapeHtml(item.term)}</dt><dd>${escapeHtml(item.definition)}</dd>`).join("")}</dl>`);
    const notes = renderListSection("Teaching notes", content.teaching_notes, (items) => items.map((item) => `<section><h5>${escapeHtml(item.heading)}</h5>${Array.isArray(item.paragraphs) ? item.paragraphs.map((paragraph) => `<p>${escapeHtml(paragraph)}</p>`).join("") : `<p>${escapeHtml(item.body)}</p>`}</section>`).join(""));
    const examples = renderListSection("Worked examples", content.worked_examples, (items) => items.map((item) => `<article class="academy-example"><h5>${escapeHtml(item.title)}</h5><p><strong>Prompt:</strong> ${escapeHtml(item.prompt)}</p>${Array.isArray(item.steps) ? `<ol>${item.steps.map((step) => `<li>${escapeHtml(step)}</li>`).join("")}</ol>` : ""}<p><strong>Model response:</strong> ${escapeHtml(item.model_response)}</p></article>`).join(""));
    const points = renderListSection("Key points to remember", content.key_points, (items) => `<ul>${items.map((item) => `<li>${escapeHtml(item)}</li>`).join("")}</ul>`);
    const references = renderListSection("Further learning", content.further_learning, (items) => `<ul>${items.map((item) => {
      const url = verifiedUrl(item.url);
      return `<li>${escapeHtml(item.title)}${url ? ` — <a href="${escapeHtml(url)}" target="_blank" rel="noopener noreferrer">source</a>` : ""}</li>`;
    }).join("")}</ul>`);
    const prerequisites = (lesson.prerequisite_knowledge || []).map((item) => `<li>${escapeHtml(item)}</li>`).join("");
    const objectives = (lesson.learning_objectives || []).map((item) => `<li>${escapeHtml(item)}</li>`).join("");
    const videoUrl = verifiedUrl(lesson.video_url);
    const video = lesson.video_status === "available" && videoUrl
      ? `<section class="academy-note-section"><h4>Video lesson</h4><video controls preload="metadata" src="${escapeHtml(videoUrl)}"></video>${lesson.video_transcript ? `<details><summary>Read video transcript</summary><p>${escapeHtml(lesson.video_transcript)}</p></details>` : ""}</section>`
      : '<p class="academy-video-note">No authorized video is available for this lesson. The written notes are complete.</p>';
    const practice = Array.isArray(content.practice) && content.practice.length
      ? '<section class="academy-note-section"><h4>Lesson practice</h4><p>Correct answers and explanations are kept on the server until you submit the practice set.</p><button class="button button-dark" id="start-academy-practice" type="button">Start practice</button><div id="academy-practice" aria-live="polite"></div></section>'
      : "";

    container.innerHTML = `<article class="academy-lesson-content">
      <button class="academy-back-button" type="button">← Back to topics</button>
      <p class="eyebrow">REVIEWED LESSON · ${escapeHtml(lesson.estimated_minutes)} MINUTES</p>
      <h3>${escapeHtml(lesson.title)}</h3>
      <p>${escapeHtml(content.introduction)}</p>
      ${objectives ? `<section class="academy-note-section"><h4>Learning objectives</h4><ul>${objectives}</ul></section>` : ""}
      ${prerequisites ? `<section class="academy-note-section"><h4>Prerequisite knowledge</h4><ul>${prerequisites}</ul></section>` : ""}
      ${terms}${notes}${examples}
      ${renderListSection("Lesson summary", content.summary ? [content.summary] : [], (items) => `<p>${escapeHtml(items[0])}</p>`)}
      ${points}
      ${practice}
      ${renderListSection("Assignment", content.assignment, (items) => `<p>${escapeHtml(items[0].title)} · ${escapeHtml(items[0].total_marks)} marks · ${escapeHtml(items[0].suggested_minutes)} minutes</p><p>${escapeHtml(items[0].instructions)}</p>`)}
      ${references}
      ${video}
      <button class="button button-dark academy-complete-button" type="button" data-progress-lesson="${escapeHtml(lesson.id)}">Mark lesson complete</button>
      <p class="academy-progress-status" aria-live="polite"></p>
    </article>`;

    container.querySelector(".academy-back-button").addEventListener("click", loadSyllabi);
    container.querySelector("[data-progress-lesson]").addEventListener("click", saveProgress);
    const practiceButton = container.querySelector("#start-academy-practice");
    if (practiceButton) practiceButton.addEventListener("click", () => startPractice(lesson.id));
    updateProgressButton(lesson.id, container.querySelector("[data-progress-lesson]"));
  }

  async function startPractice(lessonId) {
    const panel = $("#academy-practice");
    if (!session?.user) {
      panel.textContent = "Sign in with a verified account to start and save practice.";
      $("#account-button").click();
      return;
    }
    panel.textContent = "Preparing your practice…";

    const { data, error } = await client.rpc("idn_start_lesson_practice", {
      requested_lesson_id: lessonId
    });
    if (error || !data?.attempt_id || !Array.isArray(data.questions) || !data.questions.length) {
      panel.textContent = "Practice could not be started. Please try again later.";
      return;
    }

    renderPracticeQuestion(panel, data.attempt_id, data.questions, 0);
  }

  function renderPracticeQuestion(panel, attemptId, questions, questionIndex) {
    const question = questions[questionIndex];
    panel.innerHTML = `<form class="academy-practice-form">
      <p class="academy-question-count">QUESTION ${questionIndex + 1} OF ${questions.length} · ${escapeHtml(question.difficulty)} · ${escapeHtml(question.marks)} mark${Number(question.marks) === 1 ? "" : "s"}</p>
      <h5>${escapeHtml(question.prompt)}</h5>
      <fieldset><legend class="visually-hidden">Choose one answer</legend>
        ${(question.choices || []).map((choice, index) => `<label class="academy-answer-option"><input type="radio" name="academy-answer" value="${index}" required><span>${String.fromCharCode(65 + index)}. ${escapeHtml(choice)}</span></label>`).join("")}
      </fieldset>
      <button class="button button-dark" type="submit">${questionIndex === questions.length - 1 ? "Submit practice" : "Save answer and continue"}</button>
      <p class="academy-practice-status" aria-live="polite"></p>
    </form>`;

    panel.querySelector("form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const form = event.currentTarget;
      const selected = form.querySelector("input[name='academy-answer']:checked");
      const status = form.querySelector(".academy-practice-status");
      const submitButton = form.querySelector("button[type='submit']");
      if (!selected) return;
      submitButton.disabled = true;
      status.textContent = "Saving your answer…";

      const { error } = await client.rpc("idn_submit_practice_answer", {
        requested_attempt_id: attemptId,
        requested_question_id: question.id,
        submitted_response: { choice_index: Number(selected.value) }
      });
      if (error) {
        submitButton.disabled = false;
        status.textContent = "Your answer could not be saved. Please try again.";
        return;
      }

      if (questionIndex + 1 < questions.length) {
        renderPracticeQuestion(panel, attemptId, questions, questionIndex + 1);
        return;
      }

      status.textContent = "Submitting and calculating your result…";
      const { error: finishError } = await client.rpc("idn_finish_lesson_practice", {
        requested_attempt_id: attemptId
      });
      if (finishError) {
        submitButton.disabled = false;
        status.textContent = "Your answers were saved, but the result could not be finalized. Please submit again.";
        return;
      }

      const { data: review, error: reviewError } = await client.rpc("idn_get_practice_review", {
        requested_attempt_id: attemptId
      });
      if (reviewError || !review) {
        status.textContent = "Your submitted score was saved, but answer explanations could not be loaded.";
        return;
      }

      renderPracticeResult(panel, review);
    });
  }

  function renderPracticeResult(panel, review) {
    const results = Array.isArray(review.questions) ? review.questions : [];
    panel.innerHTML = `<section class="academy-practice-result">
      <p class="eyebrow">PRACTICE SUBMITTED</p>
      <h5>Score: ${escapeHtml(review.score)} / ${escapeHtml(review.total_marks)}</h5>
      ${results.map((question) => {
        const correctChoice = Number(question.answer_key?.choice_index);
        const selectedChoice = Number(question.response?.choice_index);
        return `<article class="academy-practice-review">
          <h6>${escapeHtml(question.prompt)}</h6>
          <p>${question.is_correct ? "Correct." : `Review the answer: ${escapeHtml(question.choices?.[correctChoice])}.`}</p>
          <p>${escapeHtml(question.explanation)}</p>
          <small>${escapeHtml(question.marks)} mark${Number(question.marks) === 1 ? "" : "s"} · Your answer: ${Number.isInteger(selectedChoice) ? escapeHtml(question.choices?.[selectedChoice]) : "Unanswered"}</small>
        </article>`;
      }).join("")}
      <button class="button button-outline" id="retry-academy-practice" type="button">Try again</button>
    </section>`;
    $("#retry-academy-practice").addEventListener("click", () => startPractice(selectedLesson.id));
  }

  async function updateProgressButton(lessonId, button) {
    if (!client || !session?.user) return;
    const { data, error } = await client.from("idn_lesson_progress")
      .select("completed_at")
      .eq("student_id", session.user.id)
      .eq("lesson_id", lessonId)
      .maybeSingle();
    if (error) {
      $(".academy-progress-status").textContent = "Saved progress could not be checked.";
      return;
    }
    button.textContent = data?.completed_at ? "Completed ✓ · Mark incomplete" : "Mark lesson complete";
  }

  async function saveProgress(event) {
    const button = event.currentTarget;
    const status = $(".academy-progress-status");
    if (!session?.user) {
      status.textContent = "Sign in with a verified account to save lesson progress.";
      $("#account-button").click();
      return;
    }

    const lessonId = button.dataset.progressLesson;
    const { data: existing, error: lookupError } = await client.from("idn_lesson_progress")
      .select("completed_at")
      .eq("student_id", session.user.id)
      .eq("lesson_id", lessonId)
      .maybeSingle();
    if (lookupError) {
      status.textContent = "Progress could not be loaded. Please try again.";
      return;
    }

    const completedAt = existing?.completed_at ? null : new Date().toISOString();
    const { error } = await client.from("idn_lesson_progress").upsert({
      student_id: session.user.id,
      lesson_id: lessonId,
      completed_at: completedAt,
      last_opened_at: new Date().toISOString()
    }, { onConflict: "student_id,lesson_id" });

    if (error) {
      status.textContent = "Progress could not be saved. Please try again.";
      return;
    }

    button.textContent = completedAt ? "Completed ✓ · Mark incomplete" : "Mark lesson complete";
    status.textContent = completedAt ? "Lesson progress saved to your account." : "Lesson marked incomplete.";
  }

  async function initialize() {
    if (!client) {
      showSetupMessage();
      return;
    }

    try {
      await fetchBaseCatalogue();
      levelSelect.addEventListener("change", loadSyllabi);
      curriculumSelect.addEventListener("change", loadSyllabi);
      boardSelect.addEventListener("change", loadSyllabi);
      sessionInput.addEventListener("change", loadSyllabi);
      const firstSecondaryLevel = [...levelSelect.options].find((option) => option.value === "sss-1");
      if (firstSecondaryLevel) levelSelect.value = firstSecondaryLevel.value;
      else if (levelSelect.options.length > 1) levelSelect.selectedIndex = 1;
      await loadSyllabi();
    } catch {
      showMessage("The Academy catalogue could not be initialized. Check the Supabase migration and public project configuration.", "error");
    }
  }

  window.addEventListener("idn:auth-change", (event) => {
    session = event.detail.session;
    if (selectedLesson) {
      const button = $("[data-progress-lesson]");
      if (button) updateProgressButton(selectedLesson.id, button);
    }
  });

  if (client) initialize();
  else window.addEventListener("idn:supabase-ready", (event) => {
    client = event.detail.client;
    initialize();
  }, { once: true });
})();
