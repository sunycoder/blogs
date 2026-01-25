<script lang="ts">
  import { onMount } from 'svelte';
  import Vditor from 'vditor';
  import 'vditor/dist/index.css';
  import Icon from '@iconify/svelte';

  // --- Types ---
  interface FileItem {
    name: string;
    handle?: FileSystemFileHandle; // Local mode
    path?: string;                 // GitHub mode (full path)
    sha?: string;                  // GitHub mode
    title: string;
    date: string;
    draft: boolean;
    parentHandle?: FileSystemDirectoryHandle; // Local mode parent folder
    folder: string; // Relative folder path (e.g. "spring", "java/concurrency")
  }

  type Mode = 'local' | 'github';

  interface GithubConfig {
      owner: string;
      repo: string;
      token: string;
      path: string; // e.g., src/content/posts
  }

  // --- State ---
  let mode: Mode = 'local';
  let githubConfig: GithubConfig = {
      owner: '',
      repo: '',
      token: '',
      path: 'src/content/posts'
  };
  let showSettings = false;

  let dirHandle: FileSystemDirectoryHandle | null = null;
  let files: FileItem[] = [];
  let activeFile: FileItem | null = null;
  let vditor: Vditor;
  let editorElement: HTMLElement;
  let isEditorReady = false;
  let showSidebar = true;
  let searchQuery = '';
  let isDark = false;
  let isLoading = false;
  let statusMessage = '';
  let isReady = false;
  let groupBy: 'year' | 'folder' = 'folder'; // Grouping mode

  // --- Derived ---
  interface SidebarGroup {
      name: string; // Year or Folder path
      files: FileItem[];
      isOpen: boolean;
  }

  let sidebarGroups: SidebarGroup[] = [];

  $: {
      // Update isReady derived from state
      if (mode === 'local') {
          isReady = !!dirHandle;
      } else {
          isReady = !!(githubConfig.token && (files.length > 0 || isLoading));
      }
      
      const sorted = files
        .filter(f => f.title.toLowerCase().includes(searchQuery.toLowerCase()) || f.name.toLowerCase().includes(searchQuery.toLowerCase()))
        .sort((a, b) => new Date(b.date).getTime() - new Date(a.date).getTime());
      
      const groups: Record<string, FileItem[]> = {};
      
      sorted.forEach(file => {
          let key = '';
          if (groupBy === 'year') {
              key = file.date ? new Date(file.date).getFullYear().toString() : 'Unknown';
          } else {
              key = file.folder || '(root)';
          }
          
          if (!groups[key]) groups[key] = [];
          groups[key].push(file);
      });
      
      // Preserve open state when data updates
      const oldState = sidebarGroups.reduce((acc, g) => ({...acc, [g.name]: g.isOpen}), {} as Record<string, boolean>);

      sidebarGroups = Object.keys(groups)
          .sort((a, b) => {
              if (groupBy === 'year') return b.localeCompare(a); // Newest year first
              return a.localeCompare(b); // Alphabetical folder
          })
          .map(name => ({
              name,
              files: groups[name],
              isOpen: oldState[name] !== undefined ? oldState[name] : true // Default open
          }));
  }

  function toggleGroup(name: string) {
      sidebarGroups = sidebarGroups.map(g => g.name === name ? {...g, isOpen: !g.isOpen} : g);
  }

  // --- Lifecycle ---
  onMount(() => {
    // Check dark mode
    if (document.documentElement.classList.contains('dark') || window.matchMedia('(prefers-color-scheme: dark)').matches) {
      isDark = true;
    }

    // Load GitHub config
    const savedConfig = localStorage.getItem('blog_admin_github_config');
    if (savedConfig) {
        githubConfig = JSON.parse(savedConfig);
    }
    const savedMode = localStorage.getItem('blog_admin_mode');
    if (savedMode) {
        mode = savedMode as Mode;
        if (mode === 'github' && githubConfig.token) {
            loadFiles();
        }
    }
  });

  // --- Actions ---

  function switchMode(newMode: Mode) {
      mode = newMode;
      localStorage.setItem('blog_admin_mode', mode);
      files = [];
      activeFile = null;
      if (vditor) vditor.setValue('');
      
      if (mode === 'github') {
          if (!githubConfig.token) {
              showSettings = true;
          } else {
              loadFiles();
          }
      }
  }

  function saveSettings() {
      localStorage.setItem('blog_admin_github_config', JSON.stringify(githubConfig));
      showSettings = false;
      if (mode === 'github') loadFiles();
  }

  async function openDirectory() {
    try {
      // @ts-ignore - File System Access API
      // Don't request readwrite immediately to avoid early aborts if user hesitates
      dirHandle = await window.showDirectoryPicker({
        id: 'blog-content',
        startIn: 'documents'
      });
      await loadFiles();
      if (files.length > 0) {
          statusMessage = `加载成功，共 ${files.length} 篇文章`;
          setTimeout(() => statusMessage = '', 3000);
      }
    } catch (err) {
      console.error('Failed to open directory:', err);
      if (err.name === 'AbortError') {
          statusMessage = '您取消了选择，请重试';
      } else {
          statusMessage = '打开失败: ' + err.message;
      }
    }
  }

  async function verifyPermission(handle: FileSystemHandle, readWrite = false) {
      const options = { mode: readWrite ? 'readwrite' : 'read' };
      // @ts-ignore
      if ((await handle.queryPermission(options)) === 'granted') {
          return true;
      }
      // @ts-ignore
      if ((await handle.requestPermission(options)) === 'granted') {
          return true;
      }
      return false;
  }

  async function loadFiles() {
    isLoading = true;
    files = [];
    statusMessage = '';
    
    try {
      if (mode === 'local') {
          if (!dirHandle) return;
          async function readDir(handle: FileSystemDirectoryHandle, relativePath = '') {
              // @ts-ignore
              for await (const entry of handle.values()) {
                  if (entry.kind === 'file' && entry.name.endsWith('.md')) {
                      const fileHandle = entry as FileSystemFileHandle;
                      const file = await fileHandle.getFile();
                      const text = await file.text();
                      const meta = parseFrontmatter(text);
                      
                      files.push({
                          name: entry.name,
                          handle: fileHandle,
                          parentHandle: handle, // Store parent handle for image upload
                          title: meta.title || entry.name.replace('.md', ''),
                          date: meta.published || '',
                          draft: meta.draft === 'true' || meta.draft === true,
                          folder: relativePath // Store relative path
                      });
                  } else if (entry.kind === 'directory') {
                      await readDir(entry as FileSystemDirectoryHandle, relativePath ? `${relativePath}/${entry.name}` : entry.name);
                  }
              }
          }
          await readDir(dirHandle);
          
      } else {
          // GitHub Mode - Use Tree API for recursion
          if (!githubConfig.token) return;
          
          // 1. Get default branch (usually main or master)
          const repoRes = await fetch(`https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}`, {
              headers: { 'Authorization': `Bearer ${githubConfig.token}` }
          });
          const repoData = await repoRes.json();
          const defaultBranch = repoData.default_branch;

          // 2. Get Tree recursively
          const treeUrl = `https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}/git/trees/${defaultBranch}?recursive=1`;
          const treeRes = await fetch(treeUrl, {
              headers: { 'Authorization': `Bearer ${githubConfig.token}` }
          });
          const treeData = await treeRes.json();
          
          if (treeData.truncated) {
              console.warn('GitHub Tree API truncated (repository too large)');
          }

          // 3. Filter markdown files in the target path
          const targetPath = githubConfig.path.replace(/^\/|\/$/g, ''); // Trim slashes
          const mdFiles = treeData.tree.filter((item: any) => 
              item.path.startsWith(targetPath) && item.path.endsWith('.md') && item.type === 'blob'
          );

          // 4. Fetch content for metadata (Parallel with limit)
          // To avoid rate limiting, we might want to batch this. For now, Promise.all.
          const filePromises = mdFiles.map(async (item: any) => {
              // We use the 'contents' API to get content because 'git/blobs' returns base64 which we need to decode,
              // but contents API is easier. However, contents API has rate limits.
              // Better: use raw.githubusercontent.com or Blob API. 
              // Blob API: GET /repos/:owner/:repo/git/blobs/:file_sha
              const blobRes = await fetch(item.url, {
                   headers: { 'Authorization': `Bearer ${githubConfig.token}` }
              });
              const blobData = await blobRes.json();
              const content = decodeURIComponent(escape(window.atob(blobData.content)));
              const meta = parseFrontmatter(content);
              
              const relative = item.path.slice(targetPath.length).replace(/^\//, '');
              const folder = relative.includes('/') ? relative.substring(0, relative.lastIndexOf('/')) : '';

              return {
                  name: item.path.split('/').pop(),
                  path: item.path,
                  sha: item.sha,
                  title: meta.title || item.path.split('/').pop().replace('.md', ''),
                  date: meta.published || '',
                  draft: meta.draft === 'true' || meta.draft === true,
                  folder
              };
          });
          
          files = await Promise.all(filePromises);
      }
      
      // Trigger reactivity
      files = [...files];
    } catch (err) {
      console.error('Error reading files:', err);
      statusMessage = mode === 'local' ? '读取文件失败' : 'GitHub API 错误 (请检查配置)';
    } finally {
      isLoading = false;
    }
  }

  function parseFrontmatter(text: string) {
    const match = text.match(/^---\s*[\r\n]+([\s\S]*?)[\r\n]+---\s*/);
    if (!match) return {};
    
    const frontmatter: any = {};
    const lines = match[1].split('\n');
    
    lines.forEach(line => {
        const colonIndex = line.indexOf(':');
        if (colonIndex !== -1) {
            const key = line.slice(0, colonIndex).trim();
            let value: any = line.slice(colonIndex + 1).trim();
            // Clean quotes
            if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
                value = value.slice(1, -1);
            }
            frontmatter[key] = value;
        }
    });
    return frontmatter;
  }

  async function selectFile(fileItem: FileItem) {
    activeFile = fileItem;
    let content = '';
    
    if (mode === 'local' && fileItem.handle) {
        const file = await fileItem.handle.getFile();
        content = await file.text();
    } else if (mode === 'github' && fileItem.path) {
        // We might have already fetched content in loadFiles, but fetching fresh is safer for editing
        // Actually, we fetched via download_url in loadFiles, but didn't store it.
        // Let's fetch again.
         const url = `https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}/contents/${fileItem.path}`;
         const res = await fetch(url, {
              headers: {
                  'Authorization': `Bearer ${githubConfig.token}`,
                  'Accept': 'application/vnd.github.v3+json'
              }
          });
          const data = await res.json();
          // Content is base64 encoded
          content = decodeURIComponent(escape(window.atob(data.content)));
          // Update SHA for later save
          activeFile.sha = data.sha;
    }
    
    if (vditor) {
        vditor.setValue(content);
    } else {
        initVditor(content);
    }
  }

  async function uploadImage(file: File): Promise<string | null> {
      if (!activeFile) return null;
      
      const fileName = file.name;
      // Simple collision avoidance or just overwrite? Let's keep it simple for now.
      
      try {
          if (mode === 'local') {
              // Use parent handle if available (for nested structure), otherwise dirHandle
              const targetHandle = activeFile.parentHandle || dirHandle;
              if (!targetHandle) throw new Error("No directory handle found");
              
              const hasPermission = await verifyPermission(targetHandle, true);
              if (!hasPermission) throw new Error("Permission denied");
              
              const fileHandle = await targetHandle.getFileHandle(fileName, { create: true });
              const writable = await fileHandle.createWritable();
              await writable.write(file);
              await writable.close();
              
              return `./${fileName}`;
              
          } else {
              // GitHub Mode
              // activeFile.path is full path e.g. "src/content/posts/spring/post.md"
              // We want "src/content/posts/spring/image.png"
              const dirPath = activeFile.path ? activeFile.path.substring(0, activeFile.path.lastIndexOf('/')) : githubConfig.path;
              const targetPath = `${dirPath}/${fileName}`;
              
              const reader = new FileReader();
              return new Promise((resolve, reject) => {
                  reader.onload = async () => {
                      try {
                          const base64Content = (reader.result as string).split(',')[1];
                          const url = `https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}/contents/${targetPath}`;
                          
                          // Check if exists to get SHA for update (optional, create will fail if exists without SHA but we can force update if we fetch sha first? 
                          // Or just try create. If 422, it might exist.
                          // Let's try to get SHA first to allow overwrite
                          let sha = undefined;
                          try {
                              const checkRes = await fetch(url, { headers: { 'Authorization': `Bearer ${githubConfig.token}` } });
                              if (checkRes.ok) {
                                  const checkData = await checkRes.json();
                                  sha = checkData.sha;
                              }
                          } catch (e) {}

                          const res = await fetch(url, {
                              method: 'PUT',
                              headers: {
                                  'Authorization': `Bearer ${githubConfig.token}`,
                                  'Accept': 'application/vnd.github.v3+json',
                                  'Content-Type': 'application/json'
                              },
                              body: JSON.stringify({
                                  message: `Upload ${fileName} via Blog Admin`,
                                  content: base64Content,
                                  sha
                              })
                          });
                          
                          if (!res.ok) throw new Error(await res.text());
                          resolve(`./${fileName}`);
                      } catch (e) {
                          reject(e);
                      }
                  };
                  reader.readAsDataURL(file);
              });
          }
      } catch (err) {
          console.error("Upload failed", err);
          alert("Upload failed: " + err.message);
          return null;
      }
  }

  function handleCoverUpload(event: Event) {
      const input = event.target as HTMLInputElement;
      if (input.files && input.files[0]) {
          const file = input.files[0];
          uploadImage(file).then(path => {
              if (path) {
                  // Update frontmatter image field
                  // We need to parse current content, update field, and save back
                  // But wait, we don't have a structured frontmatter object bound to UI.
                  // We only have `activeFile` metadata and `vditor` content.
                  // We need to insert it into the editor content.
                  
                  // Regex replace frontmatter image
                  const content = vditor.getValue();
                  const newContent = content.replace(/^image:\s*['"]?.*['"]?/m, `image: '${path}'`);
                  
                  // If image key doesn't exist, add it
                  const finalContent = newContent === content 
                      ? content.replace(/^---/, `---\nimage: '${path}'`) 
                      : newContent;
                      
                  vditor.setValue(finalContent);
                  saveCurrentFile(); // Auto save
              }
          });
      }
  }

  function initVditor(value: string) {
    vditor = new Vditor(editorElement, {
        height: '100%',
        value,
        mode: 'ir', // Instant Rendering
        theme: isDark ? 'dark' : 'classic',
        cache: { enable: false },
        // Use domestic CDN for faster loading if needed, or default
        cdn: 'https://cdn.jsdelivr.net/npm/vditor@3.10.4', 
        upload: {
            accept: 'image/*',
            handler: async (files) => {
                statusMessage = '正在上传图片...';
                try {
                    for (const file of files) {
                        const path = await uploadImage(file);
                        if (path) {
                            const name = file.name.replace(/\.[^/.]+$/, "");
                            vditor.insertValue(`![${name}](${path})\n`);
                        }
                    }
                } catch (e) {
                    console.error('Upload handler error:', e);
                    alert('图片插入失败');
                } finally {
                    statusMessage = '';
                }
                return null;
            }
        },
        toolbar: [
            'emoji', 'headings', 'bold', 'italic', 'strike', 'link', '|',
            'list', 'ordered-list', 'check', 'outdent', 'indent', '|',
            'quote', 'line', 'code', 'inline-code', 'insert-before', 'insert-after', '|',
            'upload', 'record', 'table', '|',
            'undo', 'redo', '|',
            'edit-mode', 'content-theme', 'code-theme', 
            'export', 
            {
                name: 'save',
                tip: '保存 (Ctrl+S)',
                icon: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M17 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V7l-4-4zm-5 16c-1.66 0-3-1.34-3-3s1.34-3 3-3 3 1.34 3 3-1.34 3-3 3zm3-10H5V5h10v4z"/></svg>',
                click: () => saveCurrentFile()
            }
        ],
        preview: {
            theme: {
                current: isDark ? 'dark' : 'light'
            }
        },
        input: (val) => {
            // Auto save logic could go here
        },
        after: () => {
            isEditorReady = true;
        }
    });
  }

  async function saveCurrentFile() {
    if (!activeFile || !vditor) return;
    
    try {
        const content = vditor.getValue();
        
        if (mode === 'local' && activeFile.handle) {
             const hasPermission = await verifyPermission(activeFile.handle, true);
             if (!hasPermission) {
                 statusMessage = '需要写入权限才能保存';
                 return;
             }
             const writable = await activeFile.handle.createWritable();
             await writable.write(content);
             await writable.close();
        } else if (mode === 'github' && activeFile.path) {
             // https://docs.github.com/en/rest/repos/contents?apiVersion=2022-11-28#create-or-update-file-contents
             const url = `https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}/contents/${activeFile.path}`;
             const base64Content = window.btoa(unescape(encodeURIComponent(content)));
             
             const body: any = {
                 message: `Update ${activeFile.name} via Blog Admin`,
                 content: base64Content,
                 sha: activeFile.sha
             };
             
             const res = await fetch(url, {
                 method: 'PUT',
                 headers: {
                    'Authorization': `Bearer ${githubConfig.token}`,
                    'Accept': 'application/vnd.github.v3+json',
                    'Content-Type': 'application/json'
                 },
                 body: JSON.stringify(body)
             });
             
             if (!res.ok) throw new Error(await res.text());
             const data = await res.json();
             activeFile.sha = data.content.sha;
        }
        
        // Update metadata in list if changed
        const meta = parseFrontmatter(content);
        activeFile.title = meta.title || activeFile.title;
        activeFile.date = meta.published || activeFile.date;
        activeFile.draft = meta.draft === 'true' || meta.draft === true;
        files = [...files]; // trigger update
        
        statusMessage = `已保存: ${new Date().toLocaleTimeString()}`;
        setTimeout(() => statusMessage = '', 3000);
    } catch (err) {
        console.error('Save failed:', err);
        statusMessage = '保存失败!';
    }
  }

  async function createNewPost() {
    // Local mode check
    if (mode === 'local' && !dirHandle) return;
    // GitHub mode check
    if (mode === 'github' && !githubConfig.token) {
        showSettings = true;
        return;
    }
    
    const slug = prompt('请输入文章文件名 (Slug), 例如: my-new-post');
    if (!slug) return;
    
    const filename = slug.endsWith('.md') ? slug : `${slug}.md`;
    
    try {
        // Check if exists
        const exists = files.some(f => f.name === filename);
        if (exists) {
             alert('文件已存在！');
             return;
        }

        const defaultContent = `---
title: 新文章标题
published: ${new Date().toISOString().split('T')[0]}
description: ''
image: ''
tags: []
category: ''
draft: true
---

开始写作...`;

        if (mode === 'local' && dirHandle) {
             const hasPermission = await verifyPermission(dirHandle, true);
             if (!hasPermission) {
                alert('需要写入权限才能创建文件');
                return;
             }
             const newFileHandle = await dirHandle.getFileHandle(filename, { create: true });
             const writable = await newFileHandle.createWritable();
             await writable.write(defaultContent);
             await writable.close();
        } else if (mode === 'github') {
             const url = `https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}/contents/${githubConfig.path}/${filename}`;
             const base64Content = window.btoa(unescape(encodeURIComponent(defaultContent)));
             
             // GitHub API: PUT /repos/{owner}/{repo}/contents/{path}
             // NOTE: When creating a new file, do NOT provide 'sha' in the body.
             const res = await fetch(url, {
                 method: 'PUT',
                 headers: {
                    'Authorization': `Bearer ${githubConfig.token}`,
                    'Accept': 'application/vnd.github.v3+json',
                    'Content-Type': 'application/json'
                 },
                 body: JSON.stringify({
                     message: `Create ${filename} via Blog Admin`,
                     content: base64Content
                 })
             });
             if (!res.ok) throw new Error(await res.text());
        }

        await loadFiles();
        
        // Find and select the new file
        const newFile = files.find(f => f.name === filename);
        if (newFile) selectFile(newFile);

    } catch (err) {
        console.error('Create failed:', err);
        alert('创建失败');
    }
  }

  async function deleteCurrentFile() {
      if (!activeFile) return;
      if (!confirm(`确定要删除 "${activeFile.title}" (${activeFile.name}) 吗? 此操作不可恢复!`)) return;

      const targetName = activeFile.name; // Store name before nullifying

      try {
          if (mode === 'local' && dirHandle) {
             const hasPermission = await verifyPermission(dirHandle, true);
             if (!hasPermission) {
                alert('需要写入权限才能删除文件');
                return;
             }
             await dirHandle.removeEntry(targetName);
          } else if (mode === 'github' && activeFile.path) {
             const url = `https://api.github.com/repos/${githubConfig.owner}/${githubConfig.repo}/contents/${activeFile.path}`;
             const res = await fetch(url, {
                 method: 'DELETE',
                 headers: {
                    'Authorization': `Bearer ${githubConfig.token}`,
                    'Accept': 'application/vnd.github.v3+json',
                    'Content-Type': 'application/json'
                 },
                 body: JSON.stringify({
                     message: `Delete ${targetName} via Blog Admin`,
                     sha: activeFile.sha
                 })
             });
             if (!res.ok) throw new Error(await res.text());
          }
          
          // Optimistic UI Update: Remove locally immediately
          files = files.filter(f => f.name !== targetName);
          activeFile = null;
          if (vditor) vditor.setValue('');
          
          statusMessage = '删除成功';
          setTimeout(() => statusMessage = '', 3000);
          
          // Background refresh to ensure consistency
          // await loadFiles(); // Optional: GitHub API might have delay, local update is enough
      } catch (err) {
          console.error('Delete failed:', err);
          alert('删除失败: ' + err.message);
      }
  }

  function exitMode() {
      // Reset to initial state
      mode = 'local';
      dirHandle = null;
      files = [];
      activeFile = null;
      if (vditor) vditor.setValue('');
      localStorage.removeItem('blog_admin_mode'); // Clear auto-login preference
  }
  
  function toggleTheme() {
      isDark = !isDark;
      if (isDark) {
          document.documentElement.classList.add('dark');
          if(vditor) vditor.setTheme('dark', 'dark', 'native');
      } else {
          document.documentElement.classList.remove('dark');
          if(vditor) vditor.setTheme('classic', 'light', 'github');
      }
  }
</script>

<div class="flex h-screen w-full bg-gray-50 dark:bg-gray-900 text-gray-900 dark:text-gray-100 overflow-hidden">
  
  {#if showSettings}
    <!-- Settings Modal -->
    <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/50 backdrop-blur-sm">
        <div class="bg-white dark:bg-gray-800 p-8 rounded-xl shadow-2xl max-w-md w-full animate-fade-in-up">
            <h2 class="text-2xl font-bold mb-6 flex items-center gap-2">
                <Icon icon="mdi:github" class="text-3xl" />
                GitHub 配置
            </h2>
            <div class="space-y-4">
                <div>
                    <label class="block text-sm font-medium mb-1">GitHub Personal Access Token</label>
                    <input type="password" bind:value={githubConfig.token} class="w-full p-2 rounded border dark:border-gray-600 bg-gray-50 dark:bg-gray-700 outline-none focus:ring-2 ring-blue-500" placeholder="ghp_..." />
                    <p class="text-xs text-gray-500 mt-1 flex justify-between">
                        <span>需要 repo 权限</span>
                        <a href="https://github.com/settings/tokens/new?scopes=repo&description=Blog%20CMS%20Access" target="_blank" class="text-blue-600 hover:underline flex items-center gap-0.5">
                            点击此处快速生成 Token <Icon icon="material-symbols:open-in-new" class="text-xs"/>
                        </a>
                    </p>
                </div>
                <div class="grid grid-cols-2 gap-4">
                    <div>
                        <label class="block text-sm font-medium mb-1">Owner (用户名)</label>
                        <input type="text" bind:value={githubConfig.owner} class="w-full p-2 rounded border dark:border-gray-600 bg-gray-50 dark:bg-gray-700 outline-none focus:ring-2 ring-blue-500" placeholder="sunycode" />
                    </div>
                    <div>
                        <label class="block text-sm font-medium mb-1">Repo (仓库名)</label>
                        <input type="text" bind:value={githubConfig.repo} class="w-full p-2 rounded border dark:border-gray-600 bg-gray-50 dark:bg-gray-700 outline-none focus:ring-2 ring-blue-500" placeholder="my-blog" />
                    </div>
                </div>
                <div>
                    <label class="block text-sm font-medium mb-1">Content Path</label>
                    <input type="text" bind:value={githubConfig.path} class="w-full p-2 rounded border dark:border-gray-600 bg-gray-50 dark:bg-gray-700 outline-none focus:ring-2 ring-blue-500" placeholder="src/content/posts" />
                </div>
            </div>
            <div class="mt-8 flex justify-end gap-3">
                <button on:click={() => showSettings = false} class="px-4 py-2 text-gray-500 hover:text-gray-700 dark:hover:text-gray-300">取消</button>
                <button on:click={saveSettings} class="px-6 py-2 bg-blue-600 hover:bg-blue-700 text-white rounded-lg font-medium">保存配置</button>
            </div>
        </div>
    </div>
  {/if}

  {#if !isReady}
    <!-- Empty State / Welcome -->
    <div class="flex-1 flex flex-col items-center justify-center p-8 text-center space-y-6">
        <div class="bg-blue-100 dark:bg-blue-900/30 p-6 rounded-full">
            <Icon icon="material-symbols:folder-open-rounded" class="text-6xl text-blue-600 dark:text-blue-400" />
        </div>
        <h1 class="text-3xl font-bold">博客文章管理</h1>
        <p class="text-gray-500 dark:text-gray-400 max-w-md">
            选择一种模式来管理您的博客文章。
        </p>
        
        <div class="flex gap-4">
            <button 
                on:click={openDirectory}
                class="px-6 py-3 bg-blue-600 hover:bg-blue-700 text-white rounded-lg font-medium shadow-lg hover:shadow-xl transition-all flex items-center gap-2"
            >
                <Icon icon="material-symbols:folder-open" class="text-xl" />
                打开本地目录
            </button>
            <button 
                on:click={() => switchMode('github')}
                class="px-6 py-3 bg-gray-800 hover:bg-gray-900 text-white rounded-lg font-medium shadow-lg hover:shadow-xl transition-all flex items-center gap-2"
            >
                <Icon icon="mdi:github" class="text-xl" />
                连接 GitHub 仓库
            </button>
        </div>
        {#if statusMessage}
            <p class="text-red-500">{statusMessage}</p>
        {/if}
    </div>
  {:else}
    <!-- Sidebar -->
    <aside 
        class={`${showSidebar ? 'w-80' : 'w-0'} bg-white dark:bg-gray-800 border-r border-gray-200 dark:border-gray-700 flex flex-col transition-all duration-300 overflow-hidden shrink-0 relative`}
    >
        <!-- Sidebar Header -->
        <div class="p-4 border-b border-gray-200 dark:border-gray-700 flex flex-col gap-3">
            <div class="flex justify-between items-center">
                <h2 class="font-bold text-lg flex items-center gap-2">
                    <button on:click={exitMode} class="hover:bg-gray-100 dark:hover:bg-gray-700 px-2 py-1 -ml-1 rounded flex items-center gap-1 text-sm font-medium text-gray-600 dark:text-gray-300 transition-colors border border-transparent hover:border-gray-200 dark:hover:border-gray-600" title="切换模式 / 退出">
                        <Icon icon="material-symbols:swap-horiz" class="text-lg" />
                        切换模式
                    </button>
                    <span class="text-gray-300 dark:text-gray-600">|</span>
                    <span class="flex items-center gap-1 text-sm">
                        <Icon icon={mode === 'local' ? "material-symbols:folder-open" : "mdi:github"} class={mode === 'local' ? "text-amber-500" : "text-gray-700 dark:text-gray-300"} />
                        {mode === 'local' ? '本地' : 'GitHub'}
                    </span>
                </h2>
                <div class="flex gap-1">
                    <button 
                        on:click={() => groupBy = groupBy === 'year' ? 'folder' : 'year'} 
                        class="p-1.5 hover:bg-gray-100 dark:hover:bg-gray-700 rounded-md text-gray-600 dark:text-gray-400" 
                        title={groupBy === 'year' ? '按文件夹分组' : '按年份分组'}
                    >
                        <Icon icon={groupBy === 'year' ? "material-symbols:folder-open-outline" : "material-symbols:calendar-today-outline"} class="text-xl" />
                    </button>
                    {#if mode === 'github'}
                        <button on:click={() => showSettings = true} class="p-1.5 hover:bg-gray-100 dark:hover:bg-gray-700 rounded-md text-gray-600 dark:text-gray-400" title="设置">
                            <Icon icon="material-symbols:settings-outline" class="text-xl" />
                        </button>
                    {/if}
                    <button on:click={createNewPost} class="p-1.5 hover:bg-gray-100 dark:hover:bg-gray-700 rounded-md text-blue-600" title="新建文章">
                        <Icon icon="material-symbols:add-circle-outline-rounded" class="text-xl" />
                    </button>
                </div>
            </div>
            <div class="relative">
                <Icon icon="material-symbols:search" class="absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" />
                <input 
                    type="text" 
                    bind:value={searchQuery}
                    placeholder="搜索文章..." 
                    class="w-full pl-9 pr-3 py-2 bg-gray-100 dark:bg-gray-900 rounded-md text-sm outline-none focus:ring-2 ring-blue-500/50"
                />
            </div>
        </div>

        <!-- File List -->
        <div class="flex-1 overflow-y-auto">
            {#if isLoading}
                <div class="p-4 text-center text-gray-400">加载中...</div>
            {:else if sidebarGroups.length === 0}
                <div class="p-4 text-center text-gray-400">无匹配文章</div>
            {:else}
                <div class="divide-y divide-gray-100 dark:divide-gray-700/50">
                    {#each sidebarGroups as group}
                        <div class="flex flex-col">
                            <button 
                                on:click={() => toggleGroup(group.name)}
                                class="flex items-center justify-between px-4 py-2 bg-gray-50 dark:bg-gray-800/50 text-xs font-bold text-gray-500 uppercase tracking-wider hover:bg-gray-100 dark:hover:bg-gray-700/50"
                            >
                                <span class="flex items-center gap-1.5">
                                    {#if groupBy === 'folder'}
                                        <Icon icon="material-symbols:folder-outline" class="text-sm" />
                                    {/if}
                                    {group.name} ({group.files.length})
                                </span>
                                <Icon icon={group.isOpen ? "material-symbols:keyboard-arrow-down" : "material-symbols:keyboard-arrow-right"} class="text-base" />
                            </button>
                            
                            {#if group.isOpen}
                                <ul>
                                    {#each group.files as file}
                                        <li>
                                            <button 
                                                on:click={() => selectFile(file)}
                                                class={`w-full text-left p-4 hover:bg-gray-50 dark:hover:bg-gray-700/50 transition-colors border-l-4 ${activeFile?.name === file.name ? 'bg-blue-50 dark:bg-blue-900/20 border-blue-500' : 'border-transparent'}`}
                                            >
                                                <div class="font-medium truncate mb-1 text-sm">{file.title}</div>
                                                <div class="flex justify-between items-center text-xs text-gray-500 dark:text-gray-400">
                                                    <span>{file.date.split('T')[0]}</span>
                                                    {#if file.draft}
                                                        <span class="px-1.5 py-0.5 bg-yellow-100 dark:bg-yellow-900/30 text-yellow-700 dark:text-yellow-500 rounded text-[10px]">草稿</span>
                                                    {/if}
                                                </div>
                                            </button>
                                        </li>
                                    {/each}
                                </ul>
                            {/if}
                        </div>
                    {/each}
                </div>
            {/if}
        </div>
        
        <!-- Sidebar Footer -->
        <div class="p-3 border-t border-gray-200 dark:border-gray-700 text-xs text-center text-gray-400">
            共 {files.length} 篇文章
        </div>
    </aside>

    <!-- Main Content -->
    <main class="flex-1 flex flex-col h-full overflow-hidden relative bg-white dark:bg-gray-900">
        <!-- Top Bar -->
        <header class="h-14 border-b border-gray-200 dark:border-gray-700 flex items-center justify-between px-4 bg-white dark:bg-gray-800 shrink-0 z-10">
            <div class="flex items-center gap-3">
                <button 
                    on:click={() => showSidebar = !showSidebar}
                    class="p-2 hover:bg-gray-100 dark:hover:bg-gray-700 rounded-md"
                >
                    <Icon icon={showSidebar ? "material-symbols:left-panel-close" : "material-symbols:left-panel-open"} class="text-xl" />
                </button>
                {#if activeFile}
                    <div class="flex flex-col">
                        <span class="font-bold text-sm leading-tight">{activeFile.title}</span>
                        <span class="text-xs text-gray-500 font-mono">{activeFile.name}</span>
                    </div>
                    <!-- Cover Image Upload -->
                    <label class="ml-4 cursor-pointer text-gray-500 hover:text-blue-600 transition-colors" title="上传封面图">
                        <Icon icon="material-symbols:image-outline" class="text-xl" />
                        <input type="file" accept="image/*" class="hidden" on:change={handleCoverUpload} />
                    </label>
                {/if}
            </div>

            <div class="flex items-center gap-2">
                {#if statusMessage}
                    <span class="text-sm text-green-600 dark:text-green-400 animate-pulse mr-4">{statusMessage}</span>
                {/if}
                
                <button 
                    on:click={toggleTheme}
                    class="p-2 hover:bg-gray-100 dark:hover:bg-gray-700 rounded-md"
                    title="切换主题"
                >
                    <Icon icon={isDark ? "material-symbols:light-mode" : "material-symbols:dark-mode"} class="text-xl" />
                </button>

                {#if activeFile}
                    <div class="h-6 w-px bg-gray-300 dark:bg-gray-600 mx-1"></div>
                    <button 
                        on:click={deleteCurrentFile}
                        class="p-2 hover:bg-red-100 dark:hover:bg-red-900/30 text-red-600 rounded-md"
                        title="删除文章"
                    >
                        <Icon icon="material-symbols:delete-outline" class="text-xl" />
                    </button>
                    <button 
                        on:click={saveCurrentFile}
                        class="px-4 py-1.5 bg-blue-600 hover:bg-blue-700 text-white rounded-md text-sm font-medium flex items-center gap-1.5"
                    >
                        <Icon icon="material-symbols:save" />
                        保存
                    </button>
                {/if}
            </div>
        </header>

        <!-- Editor Container -->
        <div class="flex-1 relative">
            {#if activeFile}
                <div bind:this={editorElement} class="absolute inset-0"></div>
            {:else}
                <div class="h-full flex flex-col items-center justify-center text-gray-400">
                    <Icon icon="material-symbols:edit-note" class="text-6xl mb-4 opacity-20" />
                    <p>选择一篇文章开始编辑，或创建新文章</p>
                </div>
            {/if}
        </div>
    </main>
  {/if}
</div>
