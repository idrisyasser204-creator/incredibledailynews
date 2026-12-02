(() => {
  const $ = (selector, root = document) => root.querySelector(selector);
  const dashboardsSection = $("#dashboards");
  if (!dashboardsSection) return;

  const workerPanel = $("#worker-dashboard");
  const editorialPanel = $("#editorial-dashboard");
  const ceoPanel = $("#ceo-dashboard");
  const workerStatus = $("#worker-status");
  const editorialStatus = $("#editorial-status");
  const ceoStatus = $("#ceo-status");
  const breakingNewsForm = $("#breaking-news-form");
  const workerList = $("#worker-list");
  const taskList = $("#task-list");
  const articleList = $("#article-list");
  const approvalList = $("#approval-list");
  const publishedList = $("#published-list");
  const approvalHistory = $("#approval-history");
  const workerForm = $("#worker-form");
  const taskForm = $("#task-form");
  const articleForm = $("#article-form");
  const departmentSelect = $("#worker-department");
  const submitArticleReview = $("#submit-article-review");
  let session = window.IDN_AUTH_SESSION || null;
  let client = window.IDN_SUPABASE_CLIENT || null;
  let articleDraftId = null;
  let mediaUploadCount = 0;

  function setStatus(element, message, isError = false) {
    if (!element) return;
    element.textContent = message;
    element.classList.toggle("dashboard-status-error", isError);
  }

  function setMessage(container, message) {
    if (!container) return;
    const item = document.createElement("li");
    item.textContent = message;
    container.replaceChildren(item);
  }

  function makeText(tag, text, className = "") {
    const node = document.createElement(tag);
    node.textContent = text == null ? "" : String(text);
    if (className) node.className = className;
    return node;
  }

  function makeButton(text, attributes = {}) {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = text;
    for (const [name, value] of Object.entries(attributes)) {
      button.dataset[name] = value;
    }
    return button;
  }

  function isSafeMediaUrl(value) {
    return typeof value === "string"
      && (/^https:\/\//i.test(value) || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?\//i.test(value));
  }

  function getRole() {
    return window.IDN_USER_ROLE || null;
  }

  function renderDashboardState() {
    const role = getRole();
    const isEditor = role === "editor" || role === "admin";
    const isAdmin = role === "admin";
    const hasAccess = Boolean(session?.user && isEditor);

    dashboardsSection.hidden = !hasAccess;
    workerPanel.hidden = !hasAccess;
    editorialPanel.hidden = !hasAccess;
    ceoPanel.hidden = !isAdmin;
    $("#worker-form").hidden = !isAdmin;
    $("#worker-list").hidden = !isAdmin;
    $("#task-form").hidden = !isAdmin;

    if (!hasAccess) {
      setStatus(workerStatus, "Worker tools require an active verified staff account.");
      setStatus(editorialStatus, "Editorial tools require an active verified editor or CEO account.");
      setStatus(ceoStatus, "CEO operations require an active CEO/admin account.");
      return;
    }

    setStatus(workerStatus, isAdmin ? "Loading staff and task records…" : "Loading your assigned tasks…");
    setStatus(editorialStatus, "Loading article drafts and submissions…");
    if (isAdmin) setStatus(ceoStatus, "Loading approval queue and publication records…");
  }

  async function loadUserRole(userId) {
    if (!client || !userId) return null;
    const { data, error } = await client.from("user_roles")
      .select("role")
      .eq("user_id", userId)
      .maybeSingle();
    if (error) throw error;
    return data?.role || null;
  }

  async function loadDepartments() {
    if (!client || !departmentSelect) return false;
    const { data, error } = await client.from("idn_departments").select("id,name").order("name");
    if (error) {
      setStatus(workerStatus, "Departments could not be loaded. Check the dashboard migration.", true);
      console.error("Could not load newsroom departments.", error);
      return false;
    }
    departmentSelect.replaceChildren();
    for (const department of data || []) {
      const option = document.createElement("option");
      option.value = department.id;
      option.textContent = department.name;
      departmentSelect.append(option);
    }
    if (!data?.length) {
      setStatus(workerStatus, "No departments are configured.", true);
      return false;
    }
    return true;
  }

  function renderWorkerList(items) {
    if (!items?.length) {
      setMessage(workerList, "No worker records are available yet.");
      return;
    }
    const rows = items.map((worker) => {
      const item = document.createElement("li");
      item.append(makeText("strong", worker.full_name || worker.user_id));
      item.append(makeText("span", `${worker.title} · ${worker.department_name} · ${worker.role} · ${worker.status}`));
      const controls = document.createElement("div");
      controls.className = "button-row";
      const status = document.createElement("select");
      status.setAttribute("aria-label", `Set status for ${worker.full_name || worker.user_id}`);
      for (const value of ["active", "suspended", "removed"]) {
        const option = document.createElement("option");
        option.value = value;
        option.textContent = value;
        option.selected = value === worker.status;
        status.append(option);
      }
      const save = makeButton("Update status");
      save.addEventListener("click", async () => {
        save.disabled = true;
        try {
          const { error } = await client.rpc("idn_update_worker_status", {
            requested_user_id: worker.user_id,
            requested_status: status.value
          });
          if (error) throw error;
          setStatus(workerStatus, "Worker status updated.");
          await Promise.all([refreshWorkers(), refreshTasks()]);
        } catch (error) {
          setStatus(workerStatus, "Worker status could not be updated.", true);
          console.error("Could not update worker status.", error);
        } finally {
          save.disabled = false;
        }
      });
      controls.append(status, save);
      item.append(controls);
      return item;
    });
    workerList.replaceChildren(...rows);
  }

  async function refreshWorkers() {
    if (!client || getRole() !== "admin") return false;
    setMessage(workerList, "Loading worker directory…");
    try {
      const { data, error } = await client.rpc("idn_get_worker_directory");
      if (error) throw error;
      renderWorkerList(data || []);
      return true;
    } catch (error) {
      setMessage(workerList, "Worker directory unavailable.");
      setStatus(workerStatus, "Worker directory could not be loaded.", true);
      console.error("Could not load worker directory.", error);
      return false;
    }
  }

  function renderTaskList(tasks) {
    if (!tasks?.length) {
      setMessage(taskList, "No tasks are assigned to this account.");
      return;
    }
    const rows = tasks.map((task) => {
      const item = document.createElement("li");
      item.append(makeText("strong", task.title));
      item.append(makeText("span", `${task.status}${task.due_at ? ` · Due ${new Date(task.due_at).toLocaleString()}` : ""}`));
      item.append(makeText("p", task.description));
      if (task.submission_note) item.append(makeText("p", `Worker update: ${task.submission_note}`));
      if (task.submission_url && /^https:\/\//i.test(task.submission_url)) {
        const link = document.createElement("a");
        link.href = task.submission_url;
        link.target = "_blank";
        link.rel = "noopener noreferrer";
        link.textContent = "Open submitted work";
        item.append(link);
      }

      const isAdmin = getRole() === "admin";
      const isAssignee = task.assignee_id === session?.user?.id;
      if (isAdmin && task.status === "submitted") {
        const actions = document.createElement("div");
        actions.className = "button-row";
        for (const [label, nextStatus] of [["Mark complete", "completed"], ["Return task", "rejected"]]) {
          const button = makeButton(label);
          button.addEventListener("click", async () => {
            let note = null;
            if (nextStatus === "rejected") {
              note = window.prompt("Explain what needs to be corrected:");
              if (note === null) return;
              if (!note.trim()) {
                setStatus(workerStatus, "A reason is required to return a task.", true);
                return;
              }
            }
            button.disabled = true;
            try {
              const { error } = await client.rpc("idn_update_task_status", {
                requested_task_id: task.id,
                requested_status: nextStatus,
                requested_note: note
              });
              if (error) throw error;
              setStatus(workerStatus, nextStatus === "completed" ? "Task marked complete." : "Task returned to the worker.");
              await refreshTasks();
            } catch (error) {
              setStatus(workerStatus, "Task status could not be updated.", true);
              console.error("Could not update task status.", error);
            } finally {
              button.disabled = false;
            }
          });
          actions.append(button);
        }
        item.append(actions);
      } else if (isAssignee && ["assigned", "in_progress", "rejected"].includes(task.status)) {
        const completionForm = document.createElement("form");
        completionForm.className = "dashboard-form";
        const noteLabel = makeText("label", "Completion note");
        const noteInput = document.createElement("textarea");
        noteInput.required = true;
        noteInput.rows = 2;
        noteLabel.append(noteInput);
        const linkLabel = makeText("label", "Work link (optional)");
        const linkInput = document.createElement("input");
        linkInput.type = "url";
        linkInput.placeholder = "https://...";
        linkLabel.append(linkInput);
        const submit = document.createElement("button");
        submit.type = "submit";
        submit.textContent = "Submit completed task";
        completionForm.append(noteLabel, linkLabel, submit);
        completionForm.addEventListener("submit", async (event) => {
          event.preventDefault();
          submit.disabled = true;
          try {
            const { error } = await client.rpc("idn_submit_task", {
              requested_task_id: task.id,
              requested_note: noteInput.value.trim(),
              requested_url: linkInput.value.trim() || null
            });
            if (error) throw error;
            setStatus(workerStatus, "Task submitted for CEO review.");
            await refreshTasks();
          } catch (error) {
            setStatus(workerStatus, "Task could not be submitted. Check that it is still assigned to you.", true);
            console.error("Could not submit worker task.", error);
          } finally {
            submit.disabled = false;
          }
        });
        item.append(completionForm);
      }
      return item;
    });
    taskList.replaceChildren(...rows);
  }

  async function refreshTasks() {
    if (!client || !session?.user) return false;
    setMessage(taskList, "Loading tasks…");
    try {
      const { data, error } = await client.from("idn_worker_tasks")
        .select("id,title,description,status,due_at,assignee_id,submission_note,submission_url")
        .order("created_at", { ascending: false })
        .limit(50);
      if (error) throw error;
      renderTaskList(data || []);
      return true;
    } catch (error) {
      setMessage(taskList, "Tasks could not be loaded.");
      setStatus(workerStatus, "Tasks could not be loaded. Check your worker assignment and database policies.", true);
      console.error("Could not load worker tasks.", error);
      return false;
    }
  }

  function articlePayload() {
    return {
      requested_title: $("#article-title").value.trim(),
      requested_summary: $("#article-summary").value.trim(),
      requested_body: $("#article-body").value.trim(),
      requested_category: $("#article-category").value.trim() || "News",
      requested_image_url: $("#article-image").value.trim() || null,
      requested_video_url: $("#article-video").value.trim() || null
    };
  }

  async function saveDraftData() {
    const payload = articlePayload();
    if (!payload.requested_title || !payload.requested_summary || !payload.requested_body) {
      throw new Error("Complete the article title, summary, and body before saving.");
    }
    if (articleDraftId) {
      const { error } = await client.rpc("idn_update_article_draft", {
        requested_article_id: articleDraftId,
        ...payload
      });
      if (error) throw error;
      return articleDraftId;
    }
    const { data, error } = await client.rpc("idn_create_article", payload);
    if (error) throw error;
    articleDraftId = data?.article_id || null;
    if (!articleDraftId) throw new Error("The database did not return the saved article ID.");
    return articleDraftId;
  }

  function fillArticleForm(article) {
    articleDraftId = article.id;
    $("#article-title").value = article.title || "";
    $("#article-category").value = article.category || "News";
    $("#article-summary").value = article.summary || "";
    $("#article-body").value = article.body || "";
    $("#article-image").value = article.image_url || "";
    $("#article-video").value = article.video_url || "";
    setStatus(editorialStatus, `Editing ${article.title}. Save changes before submitting.`);
  }

  function renderArticleList(articles) {
    if (!articles?.length) {
      setMessage(articleList, "No article drafts or submissions yet.");
      return;
    }
    const rows = articles.map((article) => {
      const item = document.createElement("li");
      item.append(makeText("strong", article.title));
      item.append(makeText("span", `${article.status} · ${article.category}`));
      if (article.author_id === session?.user?.id && ["draft", "needs_revision", "rejected"].includes(article.status)) {
        const edit = makeButton("Edit draft");
        edit.addEventListener("click", () => fillArticleForm(article));
        item.append(edit);
        const submit = makeButton("Submit for review");
        submit.addEventListener("click", async () => {
          submit.disabled = true;
          try {
            const { error } = await client.rpc("idn_submit_article_for_review", {
              requested_article_id: article.id
            });
            if (error) throw error;
            setStatus(editorialStatus, "Article submitted for CEO review.");
            await refreshArticles();
          } catch (error) {
            setStatus(editorialStatus, "Article could not be submitted. Save or correct the draft and try again.", true);
            console.error("Could not submit article for review.", error);
          } finally {
            submit.disabled = false;
          }
        });
        item.append(submit);
      }
      if (article.review_note) item.append(makeText("p", `Review note: ${article.review_note}`));
      return item;
    });
    articleList.replaceChildren(...rows);
  }

  async function refreshArticles() {
    if (!client || !session?.user) return false;
    setMessage(articleList, "Loading articles…");
    try {
      let query = client.from("idn_news_articles")
        .select("id,author_id,title,summary,body,category,image_url,video_url,status,created_at,review_note");
      if (getRole() !== "admin") query = query.eq("author_id", session.user.id);
      const { data, error } = await query.order("created_at", { ascending: false }).limit(50);
      if (error) throw error;
      renderArticleList(data || []);
      return true;
    } catch (error) {
      setMessage(articleList, "Articles could not be loaded.");
      setStatus(editorialStatus, "Article records could not be loaded.", true);
      console.error("Could not load newsroom articles.", error);
      return false;
    }
  }

  function appendPreview(item, article) {
    const details = document.createElement("details");
    const summary = document.createElement("summary");
    summary.textContent = "Preview article";
    details.append(summary);
    details.append(makeText("h4", article.title));
    details.append(makeText("p", article.summary));
    details.append(makeText("p", article.body));
    if (isSafeMediaUrl(article.image_url)) {
      const image = document.createElement("img");
      image.src = article.image_url;
      image.alt = `Article image: ${article.title}`;
      image.loading = "lazy";
      image.referrerPolicy = "no-referrer";
      details.append(image);
    }
    if (isSafeMediaUrl(article.video_url)) {
      const link = document.createElement("a");
      link.href = article.video_url;
      link.target = "_blank";
      link.rel = "noopener noreferrer";
      link.textContent = "Open attached video";
      details.append(link);
    }
    item.append(details);
  }

  async function loadApprovalHistory(articleId) {
    setMessage(approvalHistory, "Loading approval history…");
    try {
      const { data, error } = await client.rpc("idn_get_article_approval_history", {
        requested_article_id: articleId
      });
      if (error) throw error;
      if (!data?.length) {
        setMessage(approvalHistory, "No approval history is recorded for this article.");
        return;
      }
      const rows = data.map((entry) => {
        const item = document.createElement("li");
        item.append(makeText("strong", `${entry.decision} · ${entry.actor_name || "Staff account"}`));
        item.append(makeText("span", new Date(entry.created_at).toLocaleString()));
        if (entry.note) item.append(makeText("p", entry.note));
        return item;
      });
      approvalHistory.replaceChildren(...rows);
    } catch (error) {
      setMessage(approvalHistory, "Approval history could not be loaded.");
      setStatus(ceoStatus, "Approval history could not be loaded.", true);
      console.error("Could not load approval history.", error);
    }
  }

  async function handleArticleDecision(articleId, decision, button) {
    let note = null;
    if (decision !== "publish" && decision !== "unpublish") {
      note = window.prompt(decision === "approve" ? "Optional approval note:" : "Required explanation:");
      if (note === null) return;
      note = note.trim();
      if (decision !== "approve" && !note) {
        setStatus(ceoStatus, "An explanation is required for this decision.", true);
        return;
      }
    }
    const rpcNames = {
      approve: "idn_approve_article",
      reject: "idn_reject_article",
      correction: "idn_request_article_correction",
      publish: "idn_publish_article",
      unpublish: "idn_unpublish_article"
    };
    const rpcName = rpcNames[decision];
    if (!rpcName) return;
    button.disabled = true;
    setStatus(ceoStatus, `Processing ${decision}…`);
    try {
      const args = { requested_article_id: articleId };
      if (decision !== "publish" && decision !== "unpublish") args.requested_note = note;
      const { error } = await client.rpc(rpcName, args);
      if (error) throw error;
      setStatus(ceoStatus, `Article ${decision} action completed.`);
      await Promise.all([refreshPendingArticles(), refreshPublishedArticles()]);
      await loadApprovalHistory(articleId);
    } catch (error) {
      setStatus(ceoStatus, `The ${decision} action was not completed. Check article status and CEO permissions.`, true);
      console.error(`Could not ${decision} article.`, error);
    } finally {
      button.disabled = false;
    }
  }

  async function refreshPendingArticles() {
    if (!client || getRole() !== "admin") return false;
    setMessage(approvalList, "Loading approval queue…");
    try {
      const { data, error } = await client.rpc("idn_get_pending_articles");
      if (error) throw error;
      if (!data?.length) {
        setMessage(approvalList, "No articles are awaiting CEO review.");
        return true;
      }
      const rows = data.map((article) => {
        const item = document.createElement("li");
        item.append(makeText("strong", article.title));
        item.append(makeText("span", `${article.status} · ${article.category} · ${article.author_name || "Unknown author"}`));
        appendPreview(item, article);
        const controls = document.createElement("div");
        controls.className = "button-row";
        const decisions = article.status === "approved"
          ? [["Publish", "publish"]]
          : [["Approve", "approve"], ["Reject", "reject"], ["Request correction", "correction"]];
        for (const [label, decision] of decisions) {
          const button = makeButton(label);
          button.addEventListener("click", () => handleArticleDecision(article.id, decision, button));
          controls.append(button);
        }
        const history = makeButton("History");
        history.addEventListener("click", () => loadApprovalHistory(article.id));
        controls.append(history);
        item.append(controls);
        return item;
      });
      approvalList.replaceChildren(...rows);
      return true;
    } catch (error) {
      setMessage(approvalList, "The approval queue could not be loaded.");
      setStatus(ceoStatus, "Approval queue unavailable. Check the deployed migration and CEO role.", true);
      console.error("Could not load CEO approval queue.", error);
      return false;
    }
  }

  async function refreshPublishedArticles() {
    if (!client || getRole() !== "admin") return false;
    setMessage(publishedList, "Loading published articles…");
    try {
      const { data, error } = await client.from("idn_news_articles")
        .select("id,title,summary,body,category,image_url,video_url,status,author_id")
        .eq("status", "published")
        .order("published_at", { ascending: false })
        .limit(50);
      if (error) throw error;
      if (!data?.length) {
        setMessage(publishedList, "No articles are currently published.");
        return true;
      }
      const rows = data.map((article) => {
        const item = document.createElement("li");
        item.append(makeText("strong", article.title));
        item.append(makeText("span", `${article.category} · published`));
        const unpublish = makeButton("Unpublish");
        unpublish.addEventListener("click", () => handleArticleDecision(article.id, "unpublish", unpublish));
        const history = makeButton("History");
        history.addEventListener("click", () => loadApprovalHistory(article.id));
        const controls = document.createElement("div");
        controls.className = "button-row";
        controls.append(unpublish, history);
        item.append(controls);
        return item;
      });
      publishedList.replaceChildren(...rows);
      return true;
    } catch (error) {
      setMessage(publishedList, "Published article records could not be loaded.");
      setStatus(ceoStatus, "Published article list unavailable.", true);
      console.error("Could not load published articles.", error);
      return false;
    }
  }

  async function saveDraft(event) {
    event.preventDefault();
    if (!client || !session?.user) {
      setStatus(editorialStatus, "Sign in with an active editor account before saving.", true);
      return;
    }
    const submit = $("button[type='submit']", articleForm);
    submit.disabled = true;
    setStatus(editorialStatus, "Saving article draft…");
    try {
      await saveDraftData();
      setStatus(editorialStatus, "Draft saved.");
      await refreshArticles();
    } catch (error) {
      setStatus(editorialStatus, error.message || "Draft could not be saved.", true);
      console.error("Could not save article draft.", error);
    } finally {
      submit.disabled = false;
    }
  }

  async function submitForReview() {
    if (!client || !session?.user) {
      setStatus(editorialStatus, "Sign in with an active editor account before submitting.", true);
      return;
    }
    submitArticleReview.disabled = true;
    setStatus(editorialStatus, "Saving draft and submitting for review…");
    try {
      const articleId = await saveDraftData();
      const { error } = await client.rpc("idn_submit_article_for_review", {
        requested_article_id: articleId
      });
      if (error) throw error;
      setStatus(editorialStatus, "Article submitted for CEO review.");
      articleDraftId = null;
      articleForm.reset();
      await Promise.all([refreshArticles(), refreshPendingArticles()]);
    } catch (error) {
      setStatus(editorialStatus, error.message || "Article could not be submitted for review.", true);
      console.error("Could not submit article for review.", error);
    } finally {
      submitArticleReview.disabled = false;
    }
  }

  async function registerWorker(event) {
    event.preventDefault();
    if (!client || getRole() !== "admin") {
      setStatus(workerStatus, "Only an active CEO/admin can manage workers.", true);
      return;
    }
    const submit = $("button[type='submit']", workerForm);
    const formData = new FormData(workerForm);
    const payload = {
      requested_user_id: String(formData.get("workerUserId") || "").trim(),
      requested_department_id: String(formData.get("department") || "").trim(),
      requested_title: String(formData.get("workerTitle") || "").trim(),
      requested_role: String(formData.get("workerRole") || ""),
      requested_status: String(formData.get("workerStatus") || "")
    };
    submit.disabled = true;
    setStatus(workerStatus, "Saving worker assignment…");
    try {
      const { error } = await client.rpc("idn_register_worker", payload);
      if (error) throw error;
      workerForm.reset();
      setStatus(workerStatus, "Verified account added or updated as a worker.");
      await Promise.all([refreshWorkers(), refreshTasks()]);
    } catch (error) {
      setStatus(workerStatus, "Worker assignment failed. Confirm the account is verified and the department exists.", true);
      console.error("Could not register worker.", error);
    } finally {
      submit.disabled = false;
    }
  }

  async function assignTask(event) {
    event.preventDefault();
    if (!client || getRole() !== "admin") {
      setStatus(workerStatus, "Only an active CEO/admin can assign tasks.", true);
      return;
    }
    const submit = $("button[type='submit']", taskForm);
    const formData = new FormData(taskForm);
    const dueValue = String(formData.get("taskDue") || "");
    const dueDate = dueValue ? new Date(dueValue) : null;
    if (dueDate && Number.isNaN(dueDate.getTime())) {
      setStatus(workerStatus, "Enter a valid task deadline.", true);
      return;
    }
    const payload = {
      requested_assignee_id: String(formData.get("taskUserId") || "").trim(),
      requested_title: String(formData.get("taskTitle") || "").trim(),
      requested_description: String(formData.get("taskDescription") || "").trim(),
      requested_due_at: dueDate ? dueDate.toISOString() : null
    };
    submit.disabled = true;
    setStatus(workerStatus, "Assigning task…");
    try {
      const { error } = await client.rpc("idn_assign_task", payload);
      if (error) throw error;
      taskForm.reset();
      setStatus(workerStatus, "Task assigned.");
      await refreshTasks();
    } catch (error) {
      setStatus(workerStatus, "Task assignment failed. Confirm the assignee is an active worker.", true);
      console.error("Could not assign worker task.", error);
    } finally {
      submit.disabled = false;
    }
  }

  async function uploadMedia(kind) {
    const fileInput = $(`#article-${kind}-file`);
    const button = $(`#upload-article-${kind}`);
    const status = editorialStatus;
    const file = fileInput.files?.[0];
    const allowed = kind === "image"
      ? ["image/jpeg", "image/png", "image/webp", "image/gif"]
      : ["video/mp4", "video/webm"];
    if (!file) {
      setStatus(status, `Choose a ${kind} file before uploading.`, true);
      return;
    }
    if (!allowed.includes(file.type) || file.size > 50 * 1024 * 1024) {
      setStatus(status, `Choose an allowed ${kind} file under 50 MB.`, true);
      return;
    }
    if (!client || !session?.user || !["editor", "admin"].includes(getRole())) {
      setStatus(status, "Only active editorial staff can upload newsroom media.", true);
      return;
    }
    button.disabled = true;
    mediaUploadCount += 1;
    setStatus(status, `Uploading ${kind}…`);
    try {
      const extensions = {
        "image/jpeg": "jpg",
        "image/png": "png",
        "image/webp": "webp",
        "image/gif": "gif",
        "video/mp4": "mp4",
        "video/webm": "webm"
      };
      const extension = extensions[file.type];
      const randomPart = window.crypto?.randomUUID?.() || `${Date.now()}-${Math.random().toString(16).slice(2)}`;
      const objectPath = `${session.user.id}/${randomPart}.${extension}`;
      const { error } = await client.storage.from("idn-news-media").upload(objectPath, file, {
        contentType: file.type,
        cacheControl: "3600",
        upsert: false
      });
      if (error) throw error;
      const { data } = client.storage.from("idn-news-media").getPublicUrl(objectPath);
      $(`#article-${kind}`).value = data.publicUrl;
      fileInput.value = "";
      setStatus(status, `${kind === "image" ? "Image" : "Video"} uploaded. Its public URL has been attached to the draft.`);
    } catch (error) {
      setStatus(status, `${kind === "image" ? "Image" : "Video"} upload failed. Check Storage bucket and editor permissions.`, true);
      console.error(`Could not upload newsroom ${kind}.`, error);
    } finally {
      mediaUploadCount = Math.max(0, mediaUploadCount - 1);
      button.disabled = false;
    }
  }

  async function refreshBreakingNewsSetting() {
    if (!client || getRole() !== "admin") return;
    try {
      const { data, error } = await client
        .from("idn_site_settings")
        .select("value")
        .eq("key", "breaking_news")
        .maybeSingle();
      if (error) throw error;
      const value = data?.value;
      $("#breaking-news-enabled").checked = Boolean(value?.enabled);
      $("#breaking-news-text-input").value =
        typeof value?.text === "string" ? value.text : "";
    } catch (error) {
      setStatus(ceoStatus, "The breaking-news setting could not be loaded.", true);
      console.error("Could not load breaking-news setting.", error);
    }
  }

  async function saveBreakingNews(event) {
    event.preventDefault();
    if (!client || getRole() !== "admin") {
      setStatus(ceoStatus, "Only an active CEO/admin can manage breaking news.", true);
      return;
    }
    const submit = $("button[type='submit']", breakingNewsForm);
    submit.disabled = true;
    setStatus(ceoStatus, "Saving breaking-news setting…");
    try {
      const { error } = await client.rpc("idn_update_breaking_news", {
        requested_text: $("#breaking-news-text-input").value,
        requested_enabled: $("#breaking-news-enabled").checked
      });
      if (error) throw error;
      setStatus(ceoStatus, "Breaking-news setting saved.");
      await refreshBreakingNewsSetting();
    } catch (error) {
      setStatus(ceoStatus, "Breaking news could not be saved. Supply verified banner text and try again.", true);
      console.error("Could not save breaking-news setting.", error);
    } finally {
      submit.disabled = false;
    }
  }

  async function refreshDashboards() {
    renderDashboardState();
    if (!session?.user || !client) return;
    try {
      window.IDN_USER_ROLE = await loadUserRole(session.user.id);
    } catch (error) {
      window.IDN_USER_ROLE = null;
      renderDashboardState();
      setStatus(editorialStatus, "Your staff role could not be checked. Try again after verifying the database setup.", true);
      console.error("Could not load signed-in role.", error);
      return;
    }

    renderDashboardState();
    if (!["admin", "editor"].includes(getRole())) return;
    const tasks = [loadDepartments(), refreshTasks(), refreshArticles()];
    if (getRole() === "admin") {
      tasks.push(refreshWorkers(), refreshPendingArticles(), refreshPublishedArticles(), refreshBreakingNewsSetting());
    }
    const results = await Promise.all(tasks);
    if (results[0] && results[1] && (getRole() !== "admin" || results[3])) {
      setStatus(workerStatus, getRole() === "admin" ? "Worker directory and task records are ready." : "Your assigned task records are ready.");
    }
    if (results[2]) setStatus(editorialStatus, "Your drafts and submissions are ready.");
    if (getRole() === "admin" && results[4] && results[5]) {
      setStatus(ceoStatus, "Approval queue and published article records are ready.");
    }
    if (mediaUploadCount) setStatus(editorialStatus, "A media upload is still in progress.");
  }

  workerForm?.addEventListener("submit", registerWorker);
  taskForm?.addEventListener("submit", assignTask);
  articleForm?.addEventListener("submit", saveDraft);
  breakingNewsForm?.addEventListener("submit", saveBreakingNews);
  submitArticleReview?.addEventListener("click", submitForReview);
  $("#upload-article-image")?.addEventListener("click", () => uploadMedia("image"));
  $("#upload-article-video")?.addEventListener("click", () => uploadMedia("video"));

  window.addEventListener("idn:auth-change", async (event) => {
    session = event.detail?.session || null;
    window.IDN_AUTH_SESSION = session;
    if (!session?.user) window.IDN_USER_ROLE = null;
    await refreshDashboards();
  });

  window.addEventListener("idn:supabase-ready", async (event) => {
    client = event.detail?.client || null;
    session = window.IDN_AUTH_SESSION || session;
    if (session?.user) await refreshDashboards();
    else if (!client) {
      setStatus(workerStatus, "Supabase is not configured; staff operations are unavailable.", true);
      setStatus(editorialStatus, "Supabase is not configured; article operations are unavailable.", true);
      setStatus(ceoStatus, "Supabase is not configured; CEO operations are unavailable.", true);
    }
  }, { once: true });

  if (client && session?.user) void refreshDashboards();
})();
