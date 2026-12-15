// Ethan calls the two listening modes Computer and Headset. This is a silent illustration.
const panel = document.querySelector("#demo");
const modes = panel.querySelectorAll("button[data-mode]");
for (const mode of modes) {
  mode.addEventListener("click", () => {
    const headset = mode.dataset.mode === "headset";
    panel.dataset.route = mode.dataset.mode;
    for (const button of modes) button.setAttribute("aria-pressed", String(button === mode));
    panel.querySelector("#speakers").textContent = headset ? "Muted" : "Playing";
    panel.querySelector("#headset").textContent = headset ? "USB dongle" : "Relay off";
    panel.querySelector("figcaption").textContent = headset
      ? "Headset copies Loopback 1–2 to the EPOS. The speakers are muted."
      : "Computer stops the copy. The speakers play the same Scarlett mix.";
  });
}
