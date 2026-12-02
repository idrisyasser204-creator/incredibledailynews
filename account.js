(() => {
  const $ = (selector) => document.querySelector(selector);
  const dialog = $("#account-dialog");
  const notice = $("#account-notice");
  const authPanel = $("#account-auth");
  const profilePanel = $("#account-profile");
  const unverifiedPanel = $("#account-unverified");
  const signInForm = $("#sign-in-form");
  const signUpForm = $("#sign-up-form");
  const resetForm = $("#password-reset-form");
  const newPasswordForm = $("#new-password-form");
  const profileForm = $("#profile-form");
  const changePasswordForm = $("#change-password-form");
  const accountButton = $("#account-button");
  const config = window.IDN_SUPABASE_CONFIG;
  const persistenceSetting = "idn-session-persistence";
  let rememberSession = window.localStorage.getItem(persistenceSetting) !== "session";
  let client;
  let currentUser;
  let recoveringPassword = false;
  window.IDN_USER_ROLE = null;
  window.IDN_AUTH_SESSION = null;

  $("#remember-session").checked = rememberSession;

  const authStorage = {
    getItem: (key) => (rememberSession ? window.localStorage : window.sessionStorage).getItem(key),
    setItem: (key, value) => (rememberSession ? window.localStorage : window.sessionStorage).setItem(key, value),
    removeItem: (key) => {
      window.localStorage.removeItem(key);
      window.sessionStorage.removeItem(key);
    }
  };

  function setNotice(message, isError = false) {
    notice.textContent = message;
    notice.classList.toggle("is-error", isError);
  }

  function showAuthMode(mode) {
    signInForm.hidden = mode !== "signin";
    signUpForm.hidden = mode !== "signup";
    resetForm.hidden = mode !== "reset";
    newPasswordForm.hidden = mode !== "new-password";
    document.querySelectorAll("[data-account-mode]").forEach((button) => {
      button.setAttribute("aria-pressed", String(button.dataset.accountMode === mode));
    });
  }

  function setBusy(form, busy) {
    form.querySelectorAll("button[type='submit']").forEach((button) => {
      button.disabled = busy;
    });
  }

  function authRedirectUrl() {
    return window.location.href.split("#")[0];
  }

  async function loadProfile(user) {
    const { data, error } = await client.from("profiles")
      .select("full_name, username, account_type")
      .eq("id", user.id)
      .single();

    if (error) {
      setNotice("Your account is signed in, but its profile could not be loaded. Please try again later.", true);
      return;
    }

    $("#profile-email").textContent = user.email || "";
    $("#profile-name").value = data.full_name;
    $("#profile-username").value = data.username;
    $("#profile-account-type").value = data.account_type;
    setNotice("Your account profile is ready.");
  }

  async function loadAccountRole(user) {
    if (!client || !user) {
      window.IDN_USER_ROLE = null;
      return null;
    }

    const { data, error } = await client.from("user_roles")
      .select("role")
      .eq("user_id", user.id)
      .maybeSingle();

    if (error && error.code !== "PGRST116") {
      console.warn("Could not load role metadata for signed-in user.", error);
      window.IDN_USER_ROLE = null;
      return null;
    }

    window.IDN_USER_ROLE = data?.role || null;
    return window.IDN_USER_ROLE;
  }

  async function renderSession(session) {
    const user = session?.user;
    currentUser = user || null;
    window.IDN_AUTH_SESSION = session || null;
    accountButton.textContent = user ? "Account" : "Sign in";

    if (recoveringPassword) {
      authPanel.hidden = false;
      profilePanel.hidden = true;
      unverifiedPanel.hidden = true;
      return;
    }

    authPanel.hidden = Boolean(user);
    profilePanel.hidden = !user;
    unverifiedPanel.hidden = !user;

    if (!user) {
      window.IDN_USER_ROLE = null;
      unverifiedPanel.hidden = true;
      if (!newPasswordForm.hidden) return;
      showAuthMode("signin");
      return;
    }

    if (!user.email_confirmed_at) {
      window.IDN_USER_ROLE = null;
      profilePanel.hidden = true;
      unverifiedPanel.hidden = false;
      setNotice("Verify your email before using account features.");
      return;
    }

    unverifiedPanel.hidden = true;
    await loadAccountRole(user);
    await loadProfile(user);
  }

  function explainProfileError(error) {
    if (error.code === "23505") return "That username is already in use. Choose another one.";
    if (error.code === "23514") return "Use a username with 3–24 letters, numbers, or underscores.";
    return "Your profile could not be saved. Please check your details and try again.";
  }

  accountButton.addEventListener("click", async () => {
    if (!dialog.open) dialog.showModal();
    if (client) {
      const { data, error } = await client.auth.getSession();
      if (error) setNotice("We could not check your sign-in status. Please try again.", true);
      else await renderSession(data.session);
    }
  });

  $(".account-close").addEventListener("click", () => dialog.close());
  dialog.addEventListener("click", (event) => {
    if (event.target === dialog) dialog.close();
  });

  document.querySelectorAll("[data-account-mode]").forEach((button) => {
    button.addEventListener("click", () => {
      showAuthMode(button.dataset.accountMode);
      setNotice("");
    });
  });

  document.querySelectorAll("[data-toggle-password]").forEach((button) => {
    button.addEventListener("click", () => {
      const input = document.getElementById(button.dataset.togglePassword);
      const showing = input.type === "password";
      input.type = showing ? "text" : "password";
      button.textContent = showing ? "Hide" : "Show";
      button.setAttribute("aria-label", `${showing ? "Hide" : "Show"} password`);
    });
  });

  $("#forgot-password").addEventListener("click", () => {
    $("#reset-email").value = $("#login-email").value;
    showAuthMode("reset");
    setNotice("");
  });
  $("[data-return-to-signin]").addEventListener("click", () => {
    showAuthMode("signin");
    setNotice("");
  });

  signInForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!client) return;
    setBusy(signInForm, true);
    const email = $("#login-email").value.trim();
    const password = $("#login-password").value;
    const selectedPersistence = $("#remember-session").checked;

    if (selectedPersistence !== rememberSession) {
      const { error: clearError } = await client.auth.signOut({ scope: "local" });
      if (clearError) {
        setBusy(signInForm, false);
        setNotice("We could not safely change this device’s session setting. Please try again.", true);
        return;
      }
      rememberSession = selectedPersistence;
      try {
        window.localStorage.setItem(persistenceSetting, rememberSession ? "persistent" : "session");
      } catch {
        setBusy(signInForm, false);
        setNotice("This browser could not save the session preference. Please check its storage settings.", true);
        return;
      }
    }

    const { error } = await client.auth.signInWithPassword({ email, password });
    setBusy(signInForm, false);
    if (error) {
      setNotice("Sign-in failed. Check your email and password, and try again.", true);
      return;
    }
    setNotice("You are signed in.");
  });

  signUpForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!client) return;
    const password = $("#signup-password").value;
    if (password !== $("#signup-password-confirm").value) {
      setNotice("The passwords do not match.", true);
      return;
    }

    setBusy(signUpForm, true);
    const { error } = await client.auth.signUp({
      email: $("#signup-email").value.trim(),
      password,
      options: {
        emailRedirectTo: authRedirectUrl(),
        data: {
          full_name: $("#signup-name").value.trim(),
          username: $("#signup-username").value.trim().toLowerCase(),
          account_type: $("#signup-account-type").value
        }
      }
    });
    setBusy(signUpForm, false);

    if (error) {
      setNotice("We could not create the account. Check your details and try again.", true);
      return;
    }

    signUpForm.reset();
    setNotice("If registration succeeded, check your email for a verification link before signing in.");
    showAuthMode("signin");
  });

  resetForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!client) return;
    setBusy(resetForm, true);
    const { error } = await client.auth.resetPasswordForEmail($("#reset-email").value.trim(), {
      redirectTo: authRedirectUrl()
    });
    setBusy(resetForm, false);
    if (error) {
      setNotice("We could not request a reset link. Please try again later.", true);
      return;
    }
    setNotice("If the address can receive reset messages, a password-reset link will arrive shortly.");
  });

  newPasswordForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!client) return;
    const password = $("#new-password").value;
    if (password !== $("#new-password-confirm").value) {
      setNotice("The passwords do not match.", true);
      return;
    }
    setBusy(newPasswordForm, true);
    const { error } = await client.auth.updateUser({ password });
    setBusy(newPasswordForm, false);
    if (error) {
      setNotice("The password could not be updated. Use at least 12 characters and try again.", true);
      return;
    }
    newPasswordForm.reset();
    recoveringPassword = false;
    showAuthMode("signin");
    setNotice("Your password was updated.");
  });

  profileForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!client || !currentUser) return;
    setBusy(profileForm, true);
    const { data, error } = await client.from("profiles").update({
      full_name: $("#profile-name").value.trim(),
      username: $("#profile-username").value.trim().toLowerCase(),
      account_type: $("#profile-account-type").value
    }).eq("id", currentUser.id).select("full_name, username, account_type").single();
    setBusy(profileForm, false);
    if (error) {
      setNotice(explainProfileError(error), true);
      return;
    }
    $("#profile-name").value = data.full_name;
    $("#profile-username").value = data.username;
    $("#profile-account-type").value = data.account_type;
    setNotice("Your profile was saved.");
  });

  $("#show-change-password").addEventListener("click", () => {
    changePasswordForm.hidden = !changePasswordForm.hidden;
    setNotice("");
  });

  changePasswordForm.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (!client || !currentUser?.email) return;
    const password = $("#changed-password").value;
    if (password !== $("#changed-password-confirm").value) {
      setNotice("The new passwords do not match.", true);
      return;
    }

    setBusy(changePasswordForm, true);
    const { data, error: reauthenticationError } = await client.auth.signInWithPassword({
      email: currentUser.email,
      password: $("#current-password").value
    });
    if (reauthenticationError || data.user.id !== currentUser.id) {
      setBusy(changePasswordForm, false);
      setNotice("The current password was not accepted. If you do not have a password, use password reset.", true);
      return;
    }

    const { error } = await client.auth.updateUser({ password });
    setBusy(changePasswordForm, false);
    if (error) {
      setNotice("The password could not be changed. Use at least 12 characters and try again.", true);
      return;
    }
    changePasswordForm.reset();
    changePasswordForm.hidden = true;
    setNotice("Your password was changed.");
  });

  async function signOut() {
    if (!client) return;
    const { error } = await client.auth.signOut({ scope: "local" });
    if (error) {
      setNotice("We could not sign you out. Please try again.", true);
      return;
    }
    setNotice("You have signed out.");
  }

  $("#sign-out-button").addEventListener("click", signOut);
  $("#sign-out-unverified").addEventListener("click", signOut);

  const configured = config?.url && config?.anonKey;
  if (!window.supabase?.createClient || !configured) {
    document.querySelectorAll("#account-auth button[type='submit']").forEach((button) => {
      button.disabled = true;
    });
    setNotice("Account services are not configured yet. Public news remains available without an account.");
    window.dispatchEvent(new CustomEvent("idn:supabase-ready", { detail: { client: null } }));
    return;
  }

  try {
    client = window.supabase.createClient(config.url, config.anonKey, {
      auth: { autoRefreshToken: true, persistSession: true, detectSessionInUrl: true, storage: authStorage }
    });
    window.IDN_SUPABASE_CLIENT = client;
    window.dispatchEvent(new CustomEvent("idn:supabase-ready", { detail: { client } }));
  } catch {
    setNotice("Account services could not be initialized. Check the public Supabase URL and anon key.", true);
    window.dispatchEvent(new CustomEvent("idn:supabase-ready", { detail: { client: null } }));
    return;
  }

  const { data: listener } = client.auth.onAuthStateChange((event, session) => {
    if (event === "PASSWORD_RECOVERY") {
      recoveringPassword = true;
      authPanel.hidden = false;
      profilePanel.hidden = true;
      unverifiedPanel.hidden = true;
      showAuthMode("new-password");
      setNotice("Choose a new password for your account.");
      if (!dialog.open) dialog.showModal();
    }
    queueMicrotask(() => {
      renderSession(session);
      window.dispatchEvent(new CustomEvent("idn:auth-change", { detail: { session } }));
    });
  });

  client.auth.getSession().then(({ data, error }) => {
    if (error) setNotice("We could not restore your sign-in session.", true);
    else {
      renderSession(data.session);
      window.dispatchEvent(new CustomEvent("idn:auth-change", { detail: { session: data.session } }));
    }
  });

  window.addEventListener("pagehide", () => listener.subscription.unsubscribe(), { once: true });
})();
