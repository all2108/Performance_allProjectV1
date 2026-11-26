const MOD_DIR = "/data/adb/modules/Performance_AllProject";
const PERSIST_DIR = "/data/adb/AllProject_Data/Performance_AllProject";
const ENGINE = `${MOD_DIR}/apply_tweaks.sh`;
const CONF_FILE = `${PERSIST_DIR}/config.conf`;
const PRESET_FILE = `${PERSIST_DIR}/game_presets.conf`;
const LOG_FILE = "/data/local/tmp/perf_allproject.log";

let allPackages = [];
let presetMap = {};
let rawLogs = "";
let logFilter = "ALL";

function execRoot(cmd) {
    return new Promise((resolve) => {
        if (window.ksu && typeof window.ksu.exec === "function") {
            const cb = `ksu_pf_${Date.now()}_${Math.floor(Math.random() * 100000)}`;
            window[cb] = (errno, stdout, stderr) => {
                delete window[cb];
                const out = stdout != null ? String(stdout).trim() : "";
                const err = stderr != null ? String(stderr).trim() : "";
                resolve({ ok: Number(errno) === 0, out, err });
            };
            try {
                window.ksu.exec(cmd, "{}", cb);
            } catch (e) {
                try {
                    window.ksu.exec(cmd, cb);
                } catch (e2) {
                    delete window[cb];
                    resolve({ ok: false, out: "", err: "Bridge gagal" });
                }
            }
        } else {
            resolve({ ok: false, out: "", err: "KSU WebUI Bridge tidak terdeteksi" });
        }
    });
}

function showToast(msg) {
    const t = document.getElementById("toast");
    if (!t) return;
    t.innerText = msg;
    t.classList.add("show");
    setTimeout(() => t.classList.remove("show"), 2400);
}

function showExecAlert(msg) {
    const bar = document.getElementById("exec-alert");
    if (!bar) return;
    if (!msg) {
        bar.classList.add("hidden");
        return;
    }
    bar.innerText = msg;
    bar.classList.remove("hidden");
}

function handleShellResult(res) {
    const text = res.out || res.err || "Tidak ada respons shell";
    if (!res.ok || text.startsWith("ERR|")) {
        const cleanErr = text.replace(/^ERR\|/, "");
        showExecAlert(`Gagal: ${cleanErr}`);
        showToast(`Error: ${cleanErr}`);
        return false;
    }
    showExecAlert("");
    const cleanOk = text.replace(/^OK\|/, "");
    showToast(cleanOk);
    return true;
}

function openTab(name) {
    document.querySelectorAll(".pane").forEach(p => p.classList.remove("active"));
    document.querySelectorAll(".tab-btn").forEach(b => b.classList.remove("active"));
    document.getElementById(`pane-${name}`)?.classList.add("active");
    document.getElementById(`tabbtn-${name}`)?.classList.add("active");

    if (name === "games") loadGames();
    if (name === "compat") loadCompat();
    if (name === "logs") loadLogs();
}

async function verifyBridgeAndLoad() {
    const idRes = await execRoot("id -u");
    const badge = document.getElementById("bridge-badge");
    const txt = document.getElementById("bridge-txt");

    if (idRes.ok && idRes.out === "0") {
        badge.className = "glass-pill ok";
        txt.innerText = "ROOT VERIFIED";
    } else {
        badge.className = "glass-pill err";
        txt.innerText = "NO ROOT";
        showExecAlert("Gagal terhubung ke root shell KernelSU. Perintah tidak dapat dijalankan.");
        return;
    }

    await loadConfig();
    await loadCompat();
    await refreshTelemetry();
}

async function loadConfig() {
    const res = await execRoot(`cat ${CONF_FILE} 2>/dev/null`);
    if (!res.ok || !res.out) return;

    res.out.split("\n").forEach(line => {
        const [k, v] = line.trim().split("=");
        if (!k || v === undefined) return;
        if (k === "ACTIVE_PROFILE") {
            document.querySelectorAll(".prof-btn").forEach(b => b.classList.remove("active"));
            document.getElementById(`prof-${v}`)?.classList.add("active");
        } else if (k === "THERMAL_TRIGGER_C") {
            document.getElementById("in-trig").value = v;
        } else if (k === "THERMAL_RECOVER_C") {
            document.getElementById("in-rec").value = v;
        } else {
            const inp = document.getElementById(`cfg-${k}`);
            if (inp) inp.checked = (v === "1");
        }
    });
}

async function refreshTelemetry() {
    const res = await execRoot(`sh ${ENGINE} telemetry`);
    if (!res.ok || !res.out) return;

    const [saved, applied, src, fg, therm, temp, trig, rec, gov, tcp, bat] = res.out.split("|");
    document.getElementById("t-saved").innerText = (saved || "-").toUpperCase();
    document.getElementById("t-applied").innerText = `${(applied || "-").toUpperCase()} (${src || "-"})`;
    document.getElementById("t-fg").innerText = fg || "None";
    document.getElementById("t-thermal").innerText = `${therm || "Normal"} [${trig}°/${rec}°C]`;
    document.getElementById("t-gov").innerText = gov || "-";
    document.getElementById("t-tcp").innerText = `${(tcp || "-").toUpperCase()} • ${bat || 0}%`;
}

async function selectProfile(prof) {
    const res = await execRoot(`sh ${ENGINE} set_profile ${prof}`);
    if (handleShellResult(res)) {
        document.querySelectorAll(".prof-btn").forEach(b => b.classList.remove("active"));
        document.getElementById(`prof-${prof}`)?.classList.add("active");
        refreshTelemetry();
    }
}

async function toggleCfg(key, checked) {
    const val = checked ? "1" : "0";
    const res = await execRoot(`sh ${ENGINE} set_toggle ${key} ${val}`);
    if (!handleShellResult(res)) {
        const inp = document.getElementById(`cfg-${key}`);
        if (inp) inp.checked = !checked;
    }
    refreshTelemetry();
}

async function saveThermal() {
    const trig = document.getElementById("in-trig").value;
    const rec = document.getElementById("in-rec").value;
    const res = await execRoot(`sh ${ENGINE} set_thermal ${trig} ${rec}`);
    if (handleShellResult(res)) refreshTelemetry();
}

async function triggerDeepDoze() {
    const res = await execRoot(`sh ${ENGINE} deep_doze_once`);
    handleShellResult(res);
}

async function restoreStock() {
    const res = await execRoot(`sh ${ENGINE} restore_all_stock`);
    if (handleShellResult(res)) refreshTelemetry();
}

async function loadCompat() {
    const res = await execRoot(`sh ${ENGINE} compat_check`);
    if (!res.ok || !res.out) return;

    const [cpu, ppm, gpu, touch, tcp, vm, chg] = res.out.split("|");

    const disableUnsupported = (cfgKey, supported) => {
        const inp = document.getElementById(`cfg-${cfgKey}`);
        if (!inp) return;
        const row = inp.closest(".sw-row");
        if (!supported) {
            inp.checked = false;
            inp.disabled = true;
            row?.classList.add("disabled");
        } else {
            inp.disabled = false;
            row?.classList.remove("disabled");
        }
    };

    disableUnsupported("CPU_TWEAK", cpu === "1");
    disableUnsupported("PPM_EXPERIMENTAL", ppm === "1");
    disableUnsupported("TOUCH_BOOST", touch === "1");
    disableUnsupported("IO_TCP_TWEAK", tcp === "1");
    disableUnsupported("VM_TWEAK", vm === "1");
    disableUnsupported("BYPASS_CHARGING", chg === "1");

    const items = [
        { name: "CPUFreq Policy Nodes", path: "/sys/devices/system/cpu/cpufreq/policy0", ok: cpu === "1" },
        { name: "MediaTek PPM Policy", path: "/proc/ppm/policy_status", ok: ppm === "1" },
        { name: "GPU Frequency Interface", path: "/proc/gpufreq* / kgsl-3d0", ok: gpu === "1" },
        { name: "Touchscreen Boost Node", path: "fts_game_mode / touch_dev", ok: touch === "1" },
        { name: "TCP Congestion Control", path: "/proc/sys/net/ipv4/tcp_congestion_control", ok: tcp === "1" },
        { name: "VM Swappiness Control", path: "/proc/sys/vm/swappiness", ok: vm === "1" },
        { name: "Bypass Charging Interface", path: "battery/input_suspend / charging_enabled", ok: chg === "1" }
    ];

    const box = document.getElementById("compat-list");
    if (!box) return;
    box.innerHTML = items.map(it => `
        <div class="compat-item">
            <div>
                <span>${it.name}</span>
                <small>${it.path}</small>
            </div>
            <div class="${it.ok ? "tag-ok" : "tag-no"}">${it.ok ? "TERSEDIA" : "TIDAK DIDUKUNG"}</div>
        </div>
    `).join("");
}

async function loadGames() {
    const box = document.getElementById("game-list");
    if (!box) return;
    box.innerHTML = `<div class="empty">Memindai aplikasi terinstal...</div>`;

    const [pkgsRes, presetRes] = await Promise.all([
        execRoot("pm list packages -3 --user 0"),
        execRoot(`cat ${PRESET_FILE} 2>/dev/null`)
    ]);

    presetMap = {};
    if (presetRes.ok && presetRes.out) {
        presetRes.out.split("\n").forEach(line => {
            const [pkg, prof, hz] = line.trim().split("|");
            if (pkg) presetMap[pkg] = { prof: prof || "default", hz: hz || "0" };
        });
    }

    allPackages = (pkgsRes.ok && pkgsRes.out)
        ? pkgsRes.out.split("\n").map(s => s.replace("package:", "").trim()).filter(Boolean).sort()
        : [];

    renderGames();
}

function renderGames() {
    const box = document.getElementById("game-list");
    if (!box) return;
    const q = (document.getElementById("game-search")?.value || "").toLowerCase();
    const filtered = allPackages.filter(p => p.toLowerCase().includes(q));

    if (filtered.length === 0) {
        box.innerHTML = `<div class="empty">Tidak ada paket yang cocok.</div>`;
        return;
    }

    box.innerHTML = filtered.map(pkg => {
        const cur = presetMap[pkg] || { prof: "default", hz: "0" };
        const title = pkg.split(".").pop().toUpperCase();
        return `
            <div class="game-row">
                <strong>${title}</strong>
                <span>${pkg}</span>
                <div class="game-ctrls">
                    <select id="gp-${pkg}" onchange="saveGamePreset('${pkg}')">
                        <option value="default" ${cur.prof === "default" ? "selected" : ""}>Profil: Normal</option>
                        <option value="balanced" ${cur.prof === "balanced" ? "selected" : ""}>Profil: Balanced</option>
                        <option value="performance" ${cur.prof === "performance" ? "selected" : ""}>Profil: Performance</option>
                        <option value="batterysaver" ${cur.prof === "batterysaver" ? "selected" : ""}>Profil: Battery Saver</option>
                    </select>
                    <select id="ghz-${pkg}" onchange="saveGamePreset('${pkg}')">
                        <option value="0" ${cur.hz === "0" ? "selected" : ""}>Hz: Default</option>
                        <option value="60" ${cur.hz === "60" ? "selected" : ""}>Hz: 60 Hz</option>
                        <option value="90" ${cur.hz === "90" ? "selected" : ""}>Hz: 90 Hz</option>
                        <option value="120" ${cur.hz === "120" ? "selected" : ""}>Hz: 120 Hz</option>
                    </select>
                </div>
            </div>
        `;
    }).join("");
}

async function saveGamePreset(pkg) {
    const prof = document.getElementById(`gp-${pkg}`)?.value || "default";
    const hz = document.getElementById(`ghz-${pkg}`)?.value || "0";
    const res = await execRoot(`sh ${ENGINE} set_game_preset ${pkg} ${prof} ${hz}`);
    if (handleShellResult(res)) {
        presetMap[pkg] = { prof, hz };
    }
}

async function loadLogs() {
    const res = await execRoot(`tail -n 120 ${LOG_FILE} 2>/dev/null`);
    rawLogs = res.ok ? res.out : "";
    renderLogs();
}

function setLogFilter(mode) {
    logFilter = mode;
    document.querySelectorAll(".filter-bar .chip").forEach(c => c.classList.remove("active"));
    document.getElementById(`lflt-${mode}`)?.classList.add("active");
    renderLogs();
}

function renderLogs() {
    const box = document.getElementById("log-box");
    if (!box) return;
    if (!rawLogs) {
        box.innerText = "Belum ada log eksekusi.";
        return;
    }
    const lines = rawLogs.split("\n").filter(line => {
        if (logFilter === "OK") return line.includes("[OK]");
        if (logFilter === "ERR") return line.includes("[ERR]") || line.includes("[WARN]");
        return true;
    });
    box.innerText = lines.length ? lines.join("\n") : "Tidak ada log untuk filter ini.";
}

async function clearLogs() {
    await execRoot(`: > ${LOG_FILE}`);
    rawLogs = "";
    renderLogs();
    showToast("Log dibersihkan");
}

async function exportDiagnostic() {
    const res = await execRoot(`sh ${ENGINE} export_report`);
    handleShellResult(res);
}

document.addEventListener("DOMContentLoaded", () => {
    verifyBridgeAndLoad();
    setInterval(refreshTelemetry, 4000);
});