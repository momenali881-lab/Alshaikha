(() => {
  const config = window.ALSHAIKHA_SITE || {};
  const buttons = [document.getElementById("downloadButton"), document.getElementById("downloadButtonBottom")];
  const hint = document.getElementById("downloadHint");
  const version = document.getElementById("version");
  const ready = typeof config.apkUrl === "string" && /^https:\/\//i.test(config.apkUrl);
  buttons.forEach(button => {
    if (!button) return;
    if (ready) { button.href = config.apkUrl; button.removeAttribute("aria-disabled"); button.setAttribute("download", ""); }
    else { button.href = "#"; button.setAttribute("aria-disabled", "true"); button.addEventListener("click", e => e.preventDefault()); }
  });
  if (hint) hint.textContent = ready ? "تنزيل ملف Android APK" : "سيُتاح التحميل بعد رفع الملف";
  if (version) version.textContent = config.version || "أحدث إصدار";
  document.getElementById("year").textContent = new Date().getFullYear();

  const gallery = document.getElementById("gallery");
  const shots = [...gallery.querySelectorAll(".shot")];
  shots.forEach(shot => {
    const img = shot.querySelector("img");
    img.addEventListener("error", () => { shot.classList.add("missing"); shot.querySelector("figcaption").textContent = "ارفع صورة المعاينة هنا"; img.style.visibility = "hidden"; });
  });
  const dots = document.getElementById("dots");
  shots.forEach((shot, i) => {
    const dot = document.createElement("button");
    dot.type = "button"; dot.setAttribute("aria-label", "انتقل إلى الصورة " + (i + 1));
    dot.addEventListener("click", () => shot.scrollIntoView({behavior:"smooth", inline:"center", block:"nearest"}));
    dots.appendChild(dot);
  });
  const updateDots = () => {
    const center = gallery.scrollLeft + gallery.clientWidth / 2;
    let nearest = 0, distance = Infinity;
    shots.forEach((shot, i) => { const d = Math.abs(shot.offsetLeft + shot.offsetWidth/2 - center); if(d < distance){distance=d;nearest=i;} });
    [...dots.children].forEach((d,i)=>d.classList.toggle("active",i===nearest));
  };
  gallery.addEventListener("scroll", updateDots, {passive:true}); window.addEventListener("resize", updateDots); updateDots();
  document.getElementById("prev").addEventListener("click",()=>gallery.scrollBy({left:gallery.clientWidth*.75,behavior:"smooth"}));
  document.getElementById("next").addEventListener("click",()=>gallery.scrollBy({left:-gallery.clientWidth*.75,behavior:"smooth"}));
})();