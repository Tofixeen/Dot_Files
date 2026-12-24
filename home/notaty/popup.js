// Notaty UI Engine - Minimalist, Fast, Composable

document.addEventListener('DOMContentLoaded', () => {
  // Tab switching
  const tabs = document.querySelectorAll('nav button');
  const views = document.querySelectorAll('.tab-view');

  tabs.forEach(btn => {
    btn.addEventListener('click', () => {
      tabs.forEach(t => t.classList.remove('active'));
      views.forEach(v => v.classList.remove('active'));
      btn.classList.add('active');
      const target = document.getElementById(btn.getAttribute('data-view'));
      if (target) target.classList.add('active');
    });
  });

  loadConfig();
  renderCacheList();

  // Save Settings
  document.getElementById('saveCfgBtn').addEventListener('click', () => {
    const vault = document.getElementById('cfgVault').value.trim() || 'obsidian-NOTES';
    const folder = document.getElementById('cfgFolder').value.trim() || 'Notaty Highlights';

    chrome.storage.local.set({ settings: { obsidianVault: vault, obsidianFolder: folder } }, () => {
      loadConfig();
      alert('Config saved.');
    });
  });

  // Export Markdown
  document.getElementById('exportMdBtn').addEventListener('click', () => {
    chrome.storage.local.get({ highlights: [] }, (data) => {
      if (data.highlights.length === 0) return alert('Cache is empty.');
      let md = `# Notaty Web Highlights\n*Exported: ${new Date().toLocaleString()}*\n\n`;
      data.highlights.forEach((h, i) => {
        md += `### ${i + 1}. [${h.title || 'Source'}](${h.url})\n`;
        md += `> ${h.text}\n\n`;
        if (h.paragraph && h.paragraph !== h.text) {
          md += `**Paragraph context:**\n> *"${h.paragraph}"*\n\n`;
        }
        md += `*Highlight: ${h.colorName || 'standard'} | Date: ${h.timestamp}*\n\n---\n\n`;
      });
      downloadFile(md, 'notaty_highlights.md', 'text/markdown');
    });
  });

  // Bulk Obsidian Sync
  document.getElementById('obsidianBulkBtn').addEventListener('click', () => {
    chrome.storage.local.get(['highlights', 'settings'], (data) => {
      const list = data.highlights || [];
      if (list.length === 0) return alert('Cache is empty.');

      const vault = (data.settings && data.settings.obsidianVault) || 'obsidian-NOTES';
      const folder = (data.settings && data.settings.obsidianFolder) || 'Notaty Highlights';
      const fileName = `${folder}/Compilation-${new Date().toISOString().slice(0, 10)}`;

      let body = `# Web Highlights Digest\n*Generated: ${new Date().toLocaleString()}*\n\n`;
      list.forEach(h => {
        body += `### [${h.title || 'Source'}](${h.url})\n`;
        body += `> ${h.text}\n\n`;
        if (h.paragraph && h.paragraph !== h.text) {
          body += `**Context Paragraph:**\n> *"${h.paragraph}"*\n\n`;
        }
        body += `*${h.timestamp}*\n\n---\n\n`;
      });

      const uri = `obsidian://new?vault=${encodeURIComponent(vault)}&file=${encodeURIComponent(fileName)}&content=${encodeURIComponent(body)}&overwrite=true`;
      triggerUri(uri);
    });
  });

  // JSON Export
  document.getElementById('exportJsonBtn').addEventListener('click', () => {
    chrome.storage.local.get({ highlights: [] }, (data) => {
      downloadFile(JSON.stringify(data.highlights, null, 2), 'notaty_cache.json', 'application/json');
    });
  });

  // Clear Cache
  document.getElementById('clearCacheBtn').addEventListener('click', () => {
    if (confirm('Clear all cached highlights?')) {
      chrome.runtime.sendMessage({ type: 'CLEAR_ALL' }, () => renderCacheList());
    }
  });
});

function loadConfig() {
  chrome.storage.local.get({ settings: {} }, (data) => {
    const v = data.settings.obsidianVault || 'obsidian-NOTES';
    const f = data.settings.obsidianFolder || 'Notaty Highlights';
    document.getElementById('cfgVault').value = v;
    document.getElementById('cfgFolder').value = f;
    document.getElementById('obsidianVaultPreview').value = v;
  });
}

function renderCacheList() {
  chrome.storage.local.get({ highlights: [] }, (data) => {
    const container = document.getElementById('streamList');
    const badge = document.getElementById('countLabel');
    const list = data.highlights || [];

    badge.textContent = `${list.length} cached`;
    container.innerHTML = '';

    if (list.length === 0) {
      container.innerHTML = '<div class="empty">No clippings in cache.<br>Select any text to highlight & sync.</div>';
      return;
    }

    list.forEach(item => {
      const card = document.createElement('div');
      card.className = 'hl-card';

      const colorHex = item.color || '#fef08a';
      let paragraphHtml = '';
      if (item.paragraph && item.paragraph !== item.text) {
        paragraphHtml = `<div class="hl-paragraph"><strong>Paragraph:</strong> "${escapeHtml(item.paragraph)}"</div>`;
      }

      card.innerHTML = `
        <div class="hl-card-header">
          <a class="hl-source" href="${escapeHtml(item.url || '#')}" target="_blank" title="${escapeHtml(item.url || '')}">
            🌐 ${escapeHtml(item.title || item.url || 'Source')}
          </a>
          <span>${formatTime(item.timestamp)}</span>
        </div>
        <div class="hl-quote" style="border-left-color: ${colorHex}">
          ${escapeHtml(item.text)}
        </div>
        ${paragraphHtml}
        <div class="hl-actions">
          <button class="btn-sm btn-copy">Copy</button>
          <button class="btn-sm btn-obs">Obsidian</button>
          <button class="btn-sm danger btn-del">Del</button>
        </div>
      `;

      // Copy plain text with context
      card.querySelector('.btn-copy').addEventListener('click', () => {
        let text = `> ${item.text}\n\n**Website:** [${item.title}](${item.url})\n`;
        if (item.paragraph) text += `**Paragraph context:**\n> *"${item.paragraph}"*\n`;
        navigator.clipboard.writeText(text);
      });

      // Send item to Obsidian
      card.querySelector('.btn-obs').addEventListener('click', () => {
        sendSingleObsidian(item);
      });

      // Delete item
      card.querySelector('.btn-del').addEventListener('click', () => {
        chrome.runtime.sendMessage({ type: 'DELETE_ITEM', id: item.id }, () => renderCacheList());
      });

      container.appendChild(card);
    });
  });
}

function sendSingleObsidian(item) {
  chrome.storage.local.get({ settings: {} }, (data) => {
    const vault = data.settings.obsidianVault || 'obsidian-NOTES';
    const folder = data.settings.obsidianFolder || 'Notaty Highlights';
    const cleanTitle = (item.title || 'Highlight').replace(/[\/\\:*?"<>|]/g, '-').trim().substring(0, 40);
    const filePath = folder ? `${folder}/${cleanTitle}` : cleanTitle;

    let payload = `\n\n> ${item.text}\n\n**Website:** [${item.title}](${item.url})\n`;
    if (item.paragraph && item.paragraph !== item.text) {
      payload += `**Paragraph context:**\n> *"${item.paragraph}"*\n`;
    }
    payload += `*Saved: ${item.timestamp}*\n`;

    const uri = `obsidian://new?vault=${encodeURIComponent(vault)}&file=${encodeURIComponent(filePath)}&content=${encodeURIComponent(payload)}&append=true`;
    triggerUri(uri);
  });
}

function triggerUri(uri) {
  const a = document.createElement('a');
  a.href = uri;
  document.body.appendChild(a);
  a.click();
  setTimeout(() => a.remove(), 100);
}

function downloadFile(content, filename, type) {
  const blob = new Blob([content], { type: `${type};charset=utf-8` });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  setTimeout(() => {
    a.remove();
    URL.revokeObjectURL(url);
  }, 100);
}

function formatTime(iso) {
  if (!iso) return '';
  const d = new Date(iso);
  return d.toLocaleDateString(undefined, { month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit' });
}

function escapeHtml(str) {
  if (!str) return '';
  return str.replace(/[&<>"']/g, m => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
  }[m]));
}
