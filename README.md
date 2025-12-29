---
title: README
description: How to use the Neorg Refile plugin
author: Adam Kalinowski
categories: 
  - Neorg
  - Refile
  - Organization
created: 2025-12-27T19:29:58-0500
updated: 2025-12-29T00:08:09-0500
version: 1.1.1
---


# Neorg Refile

For the best experience reading this readme. please have neorg installed and open the README.norg file in in this repository in neovim.

## System Prequisites

- [ripgrep](https://github.com/BurntSushi/ripgrep)
- [fd](https://github.com/sharkdp/fd)
- [Neorg](https://github.com/nvim-neorg/neorg)

## What is Neorg Refile? 

Think of this plugin as a way to refile your notes, by treating headings and the contents of those headings as cognitie nodes.
  Now my understanding why **Neorg** and and its insperation source **Org-mode** has such a success rate and adoption in their respectie communities are for 3 main reasons.
- The contract of the syntax with the open nature of the specs of `org` and `norg` docuemnts allows for Developers to unilaterally agree on the how plugins and ergonomics should feel regardless of which document you are reading from.
- The contact does not impede on the user a philosophy itself, so a person really should be able to use whateer note taking system that the want and can be proficient in `norg`/`org` from the get go.
- The mental model is that a Note is an organism that can be mutated naturally by the user naturally by the user.

### This plugin takes this idea one step further

When using the [Neorg Roam module from Neorg Extras plugin](#neorg-extras) I was fully engrossed in how NeorgExtras worked along side Neorg.
  I found the capture commands extremely useful for tangling my adhd into organization. 
  If you hae adhd, then you know that ways to imrove organization needs to be simple, or it just will not work.
  So being able to instantly capture ideas as the came up was a game changer for me.
  There was just one problem. For the life of me I could not find a way to refile those notes with the plugin or base Neorg. 
  If this was covered by Neorg or Neorg Extras, Sorry fro repeating the work, but I ended up making a way that is accidently perfectly for me in the time being, And i know that org mode already has an excelent refile feature which is what i was basing my work off of.
  This plugin allows you to refile a node of a note. What do i mean by a node? Well this is a node. the section encompassing this one is a note. Any single section in this README is a node in your knowledge network.

### Knowledge Nodes

The reason why thinking about:
```norg 
* This is a Knowledge Node
Is this not the most coolestness thing ever?
** A nother fun fact
Did you know that possums do not carry rabbies? In fact they are immune! 
** A fact about possums
Possums are natures pest control expert! They eat ticks and many other bugs that are dangerous to you and your family.
```
  as an object the same way as you would a `class` in any other programming language is kinda the bread and butter of my point.
  Treating block as on object allows you to think about your notes as building blocks for the **Knowledge Network Program** of your mind. Ooo
	By treating your notes in this way. You can build what you know in small atoms of knowledge and then organize them when you re read your notes and compile your knowledge like your computer does.

### Ok and?

Well this plugin tries to hook into that mental model. 
- Be able to move nodes from one note to another. 
- Refile notes to predefined locations.
- and move notes with in the same document
  This is to make the process of capturing documents during the normal flow of development a bit nicer to work with, for those of us who have ocd about folder structures in their file system lol.

## Install

#### Lazy 

```lua
return {
'adamkali/neorg-refile'
}
```

## Configuration

```lua
return {
 "nvim-neorg/neorg",
 lazy = false,
 version = "*",
 config = function()
  require("neorg").setup {
   load = {
	   -- These core utils are required by the plugin so make sure to enable them
	   ["core.neorgcmd"] = { 
		   -- your config goes here
	   },
	   ["core.dirman"] = {
		   -- your config goes here
	   },
	   ["core.integrations.treesitter"] = {
		   -- your config goes here
	   },
	   ["external.refile"] = {
		   config = {
			   destinations = {
				   todo = "roam/todo.norg", -- for example
				   resturants = "roam/food/resturants.norg" -- idkidc
			   },
			   fuzzy_finder = "Telescope", -- can be fzf or snacks as well
			   continue_to_refiled_note = {
				   to = false, -- setting this to true will move you to the file where the note was refiled
				   defined = false, -- setting this to true will move you to the file where the note was defined
			   }
		   }
	   }
   }
  }
 end
}
```

## Available commands

Now that you have the plugin installed, when using any of the following commands:
1. Place your cursor over a node, that you want to refile or move
2. The content consider under the cursor is determined by the current heading you are under. So right now we are in `** Available commands` every object below until the next `**` heading or above 
3. Now run one of the following commands:

### `Neorg refile defined <note>`

Here `<note>` is the name of the note that you configured in the `external.refile.config.destinations` table, specifically the key. Where the `value` is the path to the note respectively to the `current_workspace`. After doing so it will be moved to the file that is spceified to in the `value` section. If you then specify `external.refile.config.continue_to_refiled_note.defined = true` then you will be taken to the `root:roam/todo.norg` for example.
   This command is meant to be used in such a way that you are using almost as an afterthought.
   You could bind `Neorg refile defined` in conjunction to the name of the `<note>` for 
   pneumonic familiarity.
```lua
-- in your init.lua
vim.keymap.set("n", "<leader>ndt<SOMETHING HERE>", ":Neorg refile defined <node><CR>")
vim.keymap.set("n", "<leader>nrdt", ":Neorg refile defined todo<CR>")
--                           1234     1     2      3       4
```

### `Neorg refile to` 

This command allows you to move a node from one file to anywhere in your workspace. For example if you specify `root:haskell/deeply/nested/note.norg` as the target from the picker, then the note will be placed there at the top of the neorg note. If you then specify `external.refile.config.continue_to_refiled_note.to = true` then you will be taken to the `root:roam/todo.norg` for example.

### `Neorg move up`

This command allows you to move a node up in the current file by one node. So:
```norg
* This is a Knowledge Node
 Is this not the most coolestness thing ever?
** A nother fun fact
  Did you know that possums do not carry rabbies? In fact they are immune! 
** A fact about possums
  	Possums are natures pest control expert! They eat ticks and many other bugs that are dangerous to you and your family.
```
   after using the `Neorg move up` command on `* A fact about possums`, then the document will look like this:
```norg
* This is a Knowledge Node
Is this not the most coolestness thing ever?
** A fact about possums
Possums are natures pest control expert! They eat ticks and many other bugs that are dangerous to you and your family.
** A nother fun fact
Did you know that possums do not carry rabbies? In fact they are immune! 
```

### `Neorg move down`

This command allows you to move a node down in the current file by one node. So:
```norg
* This is a Knowledge Node
Is this not the most coolestness thing ever?
** A nother fun fact
Did you know that possums do not carry rabbies? In fact they are immune! 
** A fact about possums
Possums are natures pest control expert! They eat ticks and many other bugs that are dangerous to you and your family.
```
   after using the `Neorg move down` command on  `* A nother fun fact`, then the document will look like this:
```norg
* This is a Knowledge Node
Is this not the most coolestness thing ever?
** A nother fun fact
Did you know that possums do not carry rabbies? In fact they are immune! 
** A fact about possums
Possums are natures pest control expert! They eat ticks and many other bugs that are dangerous to you and your family.
```
   Note that the end result of bothe `Neorg move up` and `Neorg move down` return the same node structure after the examples and is intential.

# Contributing

Go ahead and contribute to this project, pull requests are welcome!
   And of course if you find any bugs please let me know in an issue.
   A good contribution would be to look at [this next section](#note-on-use-of-ai).
   I had a blast working and starting this project, but there was some parts of the project where i sighed and said this is not supposed to be a chore, ergo ai. Sorry I am doing this for fun `:/`

## Note on use of AI

I have used Claude code to fill up the logic gaps. Specifically the following topics:

### `get_fuzzy_finder`

    - I really did not spend the time to figure out if the `fzf` or the `snacks` implementation was correctly working.
    - Speciffically at lines `318` and `377` of the `get_fuzzy_finder` function. 
    - This function is used to get the fuzzy finder and set up the fuzzyfinder, just to set up the `picker` function which acts as a factory for the fuzzy finder functionality.

### `log`

    - I had claude spin this in a one shot, to diagnose boundry conditions accross the different nodes of a document.
    - this gets dumped in 
```lua
_ = vim.fn.stdpath("data") .. "/neorg-refile.log" -- ~/.local/share/nvim/neorg-refile.log
```
      So if you find any bugs please let me know lol. 



# Acknowledgements

## Neorg

[Neorg](https://github.com/nvim-neorg/neorg) for the Neorg Plugin that this plugin uses and I love to use.

## Neorg Extras

[Neorg Extras](https://github.com/juniorsundar/neorg-extras) Used this plugin as a starting template for this plugin. Also The `Neorg roam capture todo` command was the soul reason for me to load to creating this plugin in the first place. 
