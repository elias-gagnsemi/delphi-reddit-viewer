# Delphi Reddit Viewer

A simple desktop application for browsing Reddit posts and comments with AI-powered sentiment analysis.

## Features

- Browse posts from any subreddit
- View nested comment threads in a tree structure
- Analyze post sentiment using OpenAI's GPT-4o-mini
- Statistics: average scores, top posts, comment counts
- Clean, native Windows UI

## Requirements

- Embarcadero Delphi 10.3+ (or compatible Rad Studio)
- Windows OS

## Usage

1. Enter a subreddit name and click **Load Posts**
2. Select a post to view details and comments
3. Click **Analyze Post Sentiment** to get AI sentiment analysis

## Architecture

- Built with Delphi/Object Pascal
- Uses Reddit's JSON API (no authentication required)
- Sentiment analysis via OpenAI proxy worker

