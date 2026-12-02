const stories = [
  {
    id: "learning-practice", category: "Education", title: "A small daily practice can make a big difference", summary: "A practical guide to building a steady revision habit ahead of exam day.", date: "2026-10-25", author: "IDN Learning Desk", featured: true,
    image: "https://images.unsplash.com/photo-1427504494785-3a9ca7044f45?auto=format&fit=crop&w=900&q=80", alt: "Students working together at a desk",
    body: "A reliable study routine does not have to be complicated. Choose one topic, work through a short set of questions, and spend a few minutes reviewing why each answer is right or wrong.\n\nThis development preview uses original sample copy. IDN will publish reviewed learning resources when its editorial and education workflows are in place."
  },
  {
    id: "community-reading", category: "Nigeria", title: "What makes a community reading space work?", summary: "Local organisers share the practical details behind welcoming places to read and learn.", date: "2026-10-24", author: "IDN Newsroom", featured: false,
    image: "https://images.unsplash.com/photo-1507842217343-583bb7270b66?auto=format&fit=crop&w=900&q=80", alt: "A bright community library lined with books",
    body: "A community reading space depends on more than shelves. Reliable opening hours, welcoming volunteers, and useful books all help make a place accessible.\n\nThis is illustrative development copy, not a reported or independently verified article."
  },
  {
    id: "digital-skills", category: "Technology", title: "Digital skills are becoming part of everyday work", summary: "From safe browsing to spreadsheets, foundational digital confidence travels across careers.", date: "2026-10-23", author: "IDN Newsroom", featured: true,
    image: "https://images.unsplash.com/photo-1516321318423-f06f85e504b3?auto=format&fit=crop&w=900&q=80", alt: "A person learning on a laptop",
    body: "Digital confidence is built through repeated, practical use: communicating clearly, keeping information organised, and understanding how to protect personal accounts.\n\nThis is a sample article for the development preview. It is not verified reporting."
  },
  {
    id: "small-business", category: "Business", title: "The everyday decisions behind a resilient small business", summary: "Keeping clear records can help owners understand what is working and plan their next step.", date: "2026-10-22", author: "IDN Newsroom", featured: false,
    image: "https://images.unsplash.com/photo-1556761175-b413da4baf72?auto=format&fit=crop&w=900&q=80", alt: "Small business owners discussing a plan",
    body: "Clear records give small business owners a more useful view of cash flow, stock, and customer demand. Simple, consistent routines can make decisions easier.\n\nThis is illustrative development copy, not verified reporting."
  },
  {
    id: "healthy-routines", category: "Health", title: "Making room for healthier routines, one step at a time", summary: "Small, repeatable changes can be easier to sustain than ambitious overhauls.", date: "2026-10-21", author: "IDN Newsroom", featured: false,
    image: "https://images.unsplash.com/photo-1506126613408-eca07ce68773?auto=format&fit=crop&w=900&q=80", alt: "A person walking outdoors in the morning",
    body: "A healthy routine is personal and can start with one manageable change. For medical advice, speak with a qualified health professional.\n\nThis is sample copy for the development preview, not medical advice or verified reporting."
  },
  {
    id: "science-class", category: "Science", title: "A hands-on question can bring science closer", summary: "Observation and careful note-taking help turn an everyday curiosity into a learning moment.", date: "2026-10-20", author: "IDN Learning Desk", featured: true,
    image: "https://images.unsplash.com/photo-1532094349884-543bc11b234d?auto=format&fit=crop&w=900&q=80", alt: "A student working with scientific equipment",
    body: "Science learning begins with a good question. Record what you observe, describe the conditions, and compare your result with a trusted source.\n\nThis development sample is not a published lesson or reported story."
  }
];

const opportunities = [
  { title: "Commonwealth Scholarships", provider: "Commonwealth Scholarship Commission", country: "United Kingdom", level: "Postgraduate", coverage: "Funding varies by award; confirm the current terms", deadline: "Check official listing", status: "DEMO · VERIFY WITH PROVIDER", url: "https://cscuk.fcdo.gov.uk/scholarships/" },
  { title: "Mastercard Foundation Scholars Program", provider: "Participating universities", country: "Multiple countries", level: "Undergraduate", coverage: "Support varies by university and programme", deadline: "Check participating university", status: "DEMO · VERIFY WITH PROVIDER", url: "https://mastercardfdn.org/all/scholars/" },
  { title: "Chevening Scholarships", provider: "UK Foreign, Commonwealth & Development Office", country: "United Kingdom", level: "Postgraduate", coverage: "Award terms and eligible costs listed by Chevening", deadline: "Check official application cycle", status: "DEMO · VERIFY WITH PROVIDER", url: "https://www.chevening.org/scholarships/" }
];

const newsCategories = ["Nigeria", "Africa", "World", "Politics", "Business", "Technology", "Sports", "Entertainment", "Education", "Health", "Science", "Lifestyle"];

const practiceQuestions = [
  { prompt: "Which word is closest in meaning to ‘diligent’?", options: ["Careless", "Hardworking", "Impatient", "Uncertain"], answer: 1, explanation: "Diligent describes someone who works carefully and steadily." },
  { prompt: "What is 15% of 200?", options: ["15", "20", "30", "35"], answer: 2, explanation: "10% of 200 is 20 and 5% is 10, so 15% is 30." },
  { prompt: "In a democracy, sovereignty ultimately rests with the…", options: ["People", "Judiciary", "Civil service", "Armed forces"], answer: 0, explanation: "In a democracy, political authority is derived from the people." }
];

const $ = (selector, root = document) => root.querySelector(selector);
const newsGrid = $("#news-grid");
const categoryFilter = $("#category-filter");
const sortFilter = $("#sort-filter");
let visibleStories = 3;
let searchTerm = "";
let currentQuestion = 0;
let correctAnswers = 0;
let answeredQuestions = 0;
let quizStarted = false;
function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[character]);
}

function isSafeMediaUrl(value) {
  return typeof value === "string"
    && (/^https:\/\//i.test(value) || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?\//i.test(value));
}

function populateSelect(select, values) {
  values.forEach((value) => {
    const option = document.createElement("option");
    option.value = value;
    option.textContent = value;
    select.append(option);
  });
}

function renderStories() {
  const selectedCategory = categoryFilter.value;
  const selectedSort = sortFilter.value;
  let filtered = stories.filter((story) => {
    const matchesCategory = selectedCategory === "all" || story.category === selectedCategory;
    const haystack = `${story.title} ${story.summary} ${story.category} ${story.author}`.toLowerCase();
    return matchesCategory && haystack.includes(searchTerm);
  });
  if (selectedSort === "featured") filtered = [...filtered].sort((first, second) => Number(second.featured) - Number(first.featured) || second.date.localeCompare(first.date));
  else filtered.sort((first, second) => second.date.localeCompare(first.date));
  const shown = filtered.slice(0, visibleStories);
  newsGrid.innerHTML = shown.map((story) => `
    <article class="news-card">
      <a class="image-link news-image" href="#article-${escapeHtml(story.id)}" data-story="${escapeHtml(story.id)}" aria-label="Read: ${escapeHtml(story.title)}"><img src="${escapeHtml(story.image)}" alt="${escapeHtml(story.alt)}" loading="lazy"></a>
      <span class="category-label">${escapeHtml(story.category.toUpperCase())} · ${story.live ? "PUBLISHED" : "DEMO"}</span>
      <h3><a href="#article-${escapeHtml(story.id)}" data-story="${escapeHtml(story.id)}">${escapeHtml(story.title)}</a></h3>
      <p>${escapeHtml(story.summary)}</p>
      <div class="story-meta"><span>${escapeHtml(story.author)}</span><time datetime="${escapeHtml(story.date)}">${new Date(`${story.date}T12:00:00`).toLocaleDateString("en-NG", { day: "numeric", month: "short", year: "numeric" })}</time></div>
    </article>`).join("");
  $("#news-empty").hidden = filtered.length !== 0;
  $("#load-more").hidden = shown.length >= filtered.length;
  $("#category-rail").querySelectorAll("button").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.category === selectedCategory));
  });
}

function openStory(storyId) {
  const story = stories.find((item) => item.id === storyId);
  if (!story) return;
  const liveLabel = story.live ? "PUBLISHED BY IDN" : "DEVELOPMENT DEMO";
  const mediaLink = isSafeMediaUrl(story.video) ? `<p><a href="${escapeHtml(story.video)}" target="_blank" rel="noopener noreferrer">Watch attached video ↗</a></p>` : "";
  const editorialNote = story.live ? "" : "<p><strong>Editorial note:</strong> This is sample development content, not verified reporting.</p>";
  $("#dialog-content").innerHTML = `<article class="dialog-article"><span class="eyebrow">${escapeHtml(story.category.toUpperCase())} · ${liveLabel}</span><h2 id="dialog-title">${escapeHtml(story.title)}</h2><div class="story-meta"><span>${escapeHtml(story.author)}</span><time datetime="${escapeHtml(story.date)}">${escapeHtml(story.date)}</time></div><img src="${escapeHtml(story.image)}" alt="${escapeHtml(story.alt)}"><p>${escapeHtml(story.summary)}</p>${story.body.split("\n\n").map((paragraph) => `<p>${escapeHtml(paragraph)}</p>`).join("")}${mediaLink}${editorialNote}</article>`;
  $("#article-dialog").showModal();
}

function syncNewsCategories() {
  const selected = categoryFilter.value || "all";
  const categoryOptions = [new Option("All coverage", "all"), ...newsCategories.map((category) => new Option(category, category))];
  categoryFilter.replaceChildren(...categoryOptions);
  categoryFilter.value = newsCategories.includes(selected) ? selected : "all";
  $("#category-rail").innerHTML = `<button type="button" data-category="all" aria-pressed="true">All stories</button>${newsCategories.map((category) => `<button type="button" data-category="${escapeHtml(category)}" aria-pressed="false">${escapeHtml(category)}</button>`).join("")}`;
}

async function loadPublishedStories(client) {
  const status = $("#news-live-status");
  if (!client) {
    status.textContent = "Live newsroom is not configured. Sample stories remain labeled as demos.";
    return;
  }
  status.textContent = "Loading published newsroom stories…";
  try {
    const { data, error } = await client.from("idn_news_articles")
      .select("id,title,summary,body,category,image_url,video_url,slug,published_at,created_at")
      .eq("status", "published")
      .order("published_at", { ascending: false })
      .limit(100);
    if (error) throw error;

    const fallbackImage = stories.find((story) => story.image)?.image || "";
    for (const article of data || []) {
      const timestamp = article.published_at || article.created_at;
      const parsedDate = new Date(timestamp);
      const date = Number.isNaN(parsedDate.getTime()) ? new Date().toISOString().slice(0, 10) : parsedDate.toISOString().slice(0, 10);
      const category = String(article.category || "News");
      if (!newsCategories.includes(category)) newsCategories.push(category);
      const image = isSafeMediaUrl(article.image_url)
        ? article.image_url
        : fallbackImage;
      stories.unshift({
        id: `published-${article.id}`,
        category,
        title: article.title,
        summary: article.summary,
        body: article.body,
        date,
        author: "IDN Newsroom",
        featured: false,
        image,
        alt: article.title,
        video: isSafeMediaUrl(article.video_url) ? article.video_url : null,
        live: true
      });
    }
    syncNewsCategories();
    visibleStories = Math.max(visibleStories, 3);
    renderStories();
    status.textContent = data?.length
      ? `${data.length} published article(s) loaded from the newsroom.`
      : "No articles are currently published. Sample stories remain labeled as demos.";
    $("#news-source-note").textContent = data?.length
      ? "PUBLISHED NEWSROOM ARTICLES · DEMOS ARE LABELED"
      : "DEVELOPMENT DEMOS · NOT VERIFIED NEWS";
  } catch (error) {
    status.textContent = "Live newsroom could not be loaded. Sample stories remain labeled as demos.";
    status.classList.add("dashboard-status-error");
    console.error("Could not load public newsroom articles.", error);
  }
}

async function loadBreakingNews(client) {
  if (!client) return;
  try {
    const { data, error } = await client
      .from("idn_site_settings")
      .select("value")
      .eq("key", "breaking_news")
      .maybeSingle();
    if (error) throw error;
    const value = data?.value;
    if (!value?.enabled || typeof value.text !== "string" || !value.text.trim()) return;
    $("#breaking-news-text").textContent = value.text.trim();
  } catch (error) {
    console.error("Could not load the breaking-news setting.", error);
  }
}

function renderOpportunities() {
  const country = $("#country-filter").value;
  const level = $("#level-filter").value;
  const matches = opportunities.filter((item) => (country === "all" || item.country === country) && (level === "all" || item.level === level));
  $("#opportunity-list").innerHTML = matches.map((item) => `
    <article class="opportunity-card"><div><span class="category-label">${escapeHtml(item.provider)}</span><h3>${escapeHtml(item.title)}</h3><p>${escapeHtml(item.coverage)}</p><div class="opportunity-detail"><span>${escapeHtml(item.country)}</span><span>${escapeHtml(item.level)}</span><span>DEADLINE: ${escapeHtml(item.deadline)}</span><span class="opportunity-status">${escapeHtml(item.status)}</span></div></div><a class="opportunity-link" href="${escapeHtml(item.url)}" target="_blank" rel="noopener noreferrer">Official source ↗</a></article>`).join("");
  $("#opportunity-empty").hidden = matches.length !== 0;
}

function showToast(message) {
  const toast = $("#toast");
  toast.textContent = message;
  toast.classList.add("visible");
  window.clearTimeout(showToast.timeout);
  showToast.timeout = window.setTimeout(() => toast.classList.remove("visible"), 3000);
}

function renderQuestion() {
  const question = practiceQuestions[currentQuestion];
  $("#quiz-progress").textContent = `QUESTION ${String(currentQuestion + 1).padStart(2, "0")} / ${String(practiceQuestions.length).padStart(2, "0")}`;
  $("#quiz-content").innerHTML = `<p class="question-count">${escapeHtml($("#exam-select").value)} · ORIGINAL PRACTICE</p><h3 class="question-prompt">${escapeHtml(question.prompt)}</h3><form id="answer-form"><div class="answer-list">${question.options.map((option, index) => `<label class="answer-option"><input type="radio" name="answer" value="${index}"><span>${String.fromCharCode(65 + index)}. ${escapeHtml(option)}</span></label>`).join("")}</div><div class="quiz-actions"><span>${currentQuestion + 1} of ${practiceQuestions.length}</span><button type="submit">${currentQuestion === practiceQuestions.length - 1 ? "Finish practice" : "Check answer"} →</button></div></form>`;
  $("#answer-form").addEventListener("submit", submitAnswer);
}

function submitAnswer(event) {
  event.preventDefault();
  const selected = $("input[name='answer']:checked", event.currentTarget);
  if (!selected) {
    showToast("Choose an answer to continue.");
    return;
  }
  const question = practiceQuestions[currentQuestion];
  const isCorrect = Number(selected.value) === question.answer;
  if (isCorrect) correctAnswers += 1;
  answeredQuestions += 1;
  const feedback = document.createElement("div");
  feedback.className = `quiz-feedback${isCorrect ? "" : " incorrect"}`;
  feedback.innerHTML = `<strong>${isCorrect ? "That's right." : "Not quite."}</strong> ${escapeHtml(question.explanation)}`;
  $("#answer-form").replaceWith(feedback);
  const actions = document.createElement("div");
  actions.className = "quiz-actions";
  actions.innerHTML = `<span>${answeredQuestions} of ${practiceQuestions.length} answered</span><button type="button">${answeredQuestions === practiceQuestions.length ? "See my result" : "Next question →"}</button>`;
  $("#quiz-content").append(actions);
  $("button", actions).addEventListener("click", () => {
    currentQuestion += 1;
    if (currentQuestion === practiceQuestions.length) renderQuizResult();
    else renderQuestion();
  });
}

function renderQuizResult() {
  const percent = Math.round((correctAnswers / practiceQuestions.length) * 100);
  $("#quiz-progress").textContent = "PRACTICE COMPLETE";
  $("#quiz-content").innerHTML = `<div class="quiz-result"><span class="eyebrow">YOUR DEMO RESULT</span><strong>${percent}%</strong><h3>${correctAnswers} of ${practiceQuestions.length} correct</h3><p>Review the explanations above, then try again when you are ready. This result is not saved to an account.</p><button class="button button-dark" id="retry-quiz" type="button">Try again ↻</button></div>`;
  $("#retry-quiz").addEventListener("click", startQuiz);
}

function startQuiz() {
  currentQuestion = 0;
  correctAnswers = 0;
  answeredQuestions = 0;
  quizStarted = true;
  renderQuestion();
}

populateSelect(categoryFilter, newsCategories);
populateSelect($("#country-filter"), [...new Set(opportunities.map((item) => item.country))].sort());
populateSelect($("#level-filter"), [...new Set(opportunities.map((item) => item.level))].sort());
syncNewsCategories();
renderStories();
renderOpportunities();

$("#edition-date").textContent = new Intl.DateTimeFormat("en-NG", {
  weekday: "long",
  day: "numeric",
  month: "long",
  year: "numeric"
}).format(new Date()).toUpperCase();

window.addEventListener("idn:supabase-ready", (event) => {
  const client = event.detail?.client || null;
  void loadPublishedStories(client);
  void loadBreakingNews(client);
}, { once: true });

categoryFilter.addEventListener("change", () => { visibleStories = 3; renderStories(); });
sortFilter.addEventListener("change", renderStories);
$("#category-rail").addEventListener("click", (event) => {
  const button = event.target.closest("button[data-category]");
  if (!button) return;
  categoryFilter.value = button.dataset.category;
  visibleStories = 3;
  searchTerm = "";
  renderStories();
});
$("#load-more").addEventListener("click", () => { visibleStories += 3; renderStories(); });
newsGrid.addEventListener("click", (event) => {
  const link = event.target.closest("[data-story]");
  if (!link) return;
  event.preventDefault();
  openStory(link.dataset.story);
});
$("#country-filter").addEventListener("change", renderOpportunities);
$("#level-filter").addEventListener("change", renderOpportunities);
$("#start-quiz").addEventListener("click", startQuiz);
$("#exam-select").addEventListener("change", () => {
  if (quizStarted && currentQuestion < practiceQuestions.length) startQuiz();
});
$(".dialog-close").addEventListener("click", () => $("#article-dialog").close());
$("#article-dialog").addEventListener("click", (event) => {
  if (event.target === event.currentTarget) event.currentTarget.close();
});
$(".menu-toggle").addEventListener("click", (event) => {
  const open = $("#primary-nav").classList.toggle("open");
  event.currentTarget.setAttribute("aria-expanded", String(open));
});
$("#primary-nav").addEventListener("click", (event) => {
  if (!event.target.closest("a")) return;
  $("#primary-nav").classList.remove("open");
  $(".menu-toggle").setAttribute("aria-expanded", "false");
});
$(".search-toggle").addEventListener("click", (event) => {
  const form = $("#site-search");
  const open = form.hidden;
  form.hidden = !open;
  event.currentTarget.setAttribute("aria-expanded", String(open));
  if (open) $("#search-input").focus();
});
$("#site-search").addEventListener("submit", (event) => {
  event.preventDefault();
  searchTerm = $("#search-input").value.trim().toLowerCase();
  visibleStories = stories.length;
  categoryFilter.value = "all";
  renderStories();
  $("#site-search").hidden = true;
  $(".search-toggle").setAttribute("aria-expanded", "false");
  $("#latest").scrollIntoView({ behavior: "smooth" });
  if (!searchTerm) showToast("Showing all demo stories.");
});
$(".theme-toggle").addEventListener("click", () => {
  const dark = document.body.classList.toggle("dark-theme");
  document.querySelector('meta[name="theme-color"]').content = dark ? "#1b1b1a" : "#f7f5f1";
  $(".theme-toggle").setAttribute("aria-label", dark ? "Switch to light theme" : "Switch to dark theme");
});
$(".announcement-close").addEventListener("click", () => $("#announcement").remove());
$("#newsletter-form").addEventListener("submit", (event) => {
  event.preventDefault();
  $("#newsletter-message").textContent = "Thanks for your interest. Newsletter delivery is not connected in this demo.";
  $("#newsletter-email").value = "";
});