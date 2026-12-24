" ============================================================================
" 1. GENERAL SETTINGS
" ============================================================================
set number                  " Show line numbers
set relativenumber          " Show relative line numbers
set mouse=a                 " Enable mouse support in all modes
set clipboard=unnamedplus   " Use system clipboard
set syntax=on               " Enable syntax highlighting
set termguicolors           " Enable 24-bit RGB colors
set nocompatible
" Search settings
set hlsearch                " Highlight search matches
set incsearch               " Incremental search (show matches while typing)
set ignorecase              " Ignore case when searching...
set smartcase               " ...unless the query contains capital letters

" Indentation & Tabs
set tabstop=4               " Number of visual spaces per TAB
set softtabstop=4           " Number of spaces in tab when editing
set shiftwidth=4            " Number of spaces to use for autoindent
set expandtab               " Convert tabs to spaces
set smartindent             " Insert indents automatically

" UI Configuration
set splitright              " Vertical splits open to the right
set splitbelow              " Horizontal splits open below
set scrolloff=8             " Keep at least 8 lines above/below cursor
set signcolumn=yes          " Always show the sign column

" ============================================================================
" 2. KEY MAPPINGS
" ============================================================================
" Set leader key to spacebar (default is backward slash)
let mapleader = " "

" Fast saving and quitting
nnoremap <leader>w :w<CR>
nnoremap <leader>q :q<CR>

" Clear search highlighting with Esc
nnoremap <silent> <Esc> :noh<CR>

" Easy split navigation (Ctrl + h/j/k/l)
nnoremap <C-h> <C-w>h
nnoremap <C-j> <C-w>j
nnoremap <C-k> <C-w>k
nnoremap <C-l> <C-w>l

" Stay in visual mode when indenting text
vnoremap < <gv
vnoremap > >gv
filetype plugin on
colorscheme desert

Plug 'vimwiki/vimwiki'

