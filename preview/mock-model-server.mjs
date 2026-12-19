#!/usr/bin/env node
/**
 * Local OpenAI-compatible echo model for LibreChat previews and smoke tests.
 * It returns the user's last message with a short prefix. It does not call an
 * external service and it is not an AI model. LibreChat is MIT licensed.
 */
import http from 'node:http';

const host = process.env.PREVIEW_MODEL_HOST || '127.0.0.1';
const port = Number(process.env.PREVIEW_MODEL_PORT || 4010);

function textFromContent(content) {
  if (typeof content === 'string') {
    return content;
  }
  if (Array.isArray(content)) {
    return content
      .map((part) => {
        if (typeof part === 'string') return part;
        if (part && typeof part.text === 'string') return part.text;
        if (part && typeof part.content === 'string') return part.content;
        return '';
      })
      .filter(Boolean)
      .join(' ');
  }
  return content == null ? '' : JSON.stringify(content);
}

function lastUserText(messages) {
  if (!Array.isArray(messages)) return '';
  for (let i = messages.length - 1; i >= 0; i -= 1) {
    const message = messages[i];
    if (message && message.role === 'user') {
      return textFromContent(message.content).trim();
    }
  }
  return '';
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}

const server = http.createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    sendJson(res, 200, { ok: true, model: 'preview-echo' });
    return;
  }

  if (req.method !== 'POST' || req.url !== '/v1/chat/completions') {
    sendJson(res, 404, { error: { message: 'Not found', type: 'invalid_request_error' } });
    return;
  }

  let raw = '';
  req.setEncoding('utf8');
  req.on('data', (chunk) => {
    raw += chunk;
    if (raw.length > 2_000_000) {
      req.destroy();
    }
  });
  req.on('end', () => {
    let body;
    try {
      body = JSON.parse(raw || '{}');
    } catch {
      sendJson(res, 400, { error: { message: 'Invalid JSON body', type: 'invalid_request_error' } });
      return;
    }

    const userText = lastUserText(body.messages);
    const reply = `Preview Echo: ${userText || 'Hello from the local preview model.'}`;
    const id = `chatcmpl-preview-${Date.now()}`;
    const created = Math.floor(Date.now() / 1000);
    const model = body.model || 'preview-echo';

    if (body.stream !== true) {
      sendJson(res, 200, {
        id,
        object: 'chat.completion',
        created,
        model,
        choices: [
          {
            index: 0,
            message: { role: 'assistant', content: reply },
            finish_reason: 'stop',
          },
        ],
        usage: { prompt_tokens: 8, completion_tokens: 12, total_tokens: 20 },
      });
      return;
    }

    res.writeHead(200, {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-cache, no-transform',
      Connection: 'keep-alive',
      'X-Accel-Buffering': 'no',
    });

    const sendChunk = (payload) => {
      res.write(`data: ${JSON.stringify(payload)}\n\n`);
    };

    sendChunk({
      id,
      object: 'chat.completion.chunk',
      created,
      model,
      choices: [{ index: 0, delta: { role: 'assistant', content: '' }, finish_reason: null }],
    });

    const characters = Array.from(reply);
    for (let i = 0; i < characters.length; i += 24) {
      sendChunk({
        id,
        object: 'chat.completion.chunk',
        created,
        model,
        choices: [
          {
            index: 0,
            delta: { content: characters.slice(i, i + 24).join('') },
            finish_reason: null,
          },
        ],
      });
    }

    sendChunk({
      id,
      object: 'chat.completion.chunk',
      created,
      model,
      choices: [{ index: 0, delta: {}, finish_reason: 'stop' }],
    });

    if (body.stream_options && body.stream_options.include_usage) {
      sendChunk({
        id,
        object: 'chat.completion.chunk',
        created,
        model,
        choices: [],
        usage: { prompt_tokens: 8, completion_tokens: 12, total_tokens: 20 },
      });
    }

    res.end('data: [DONE]\n\n');
  });
});

server.listen(port, host, () => {
  console.log(`Preview Echo model listening at http://${host}:${port}/v1`);
});

function shutdown() {
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3000).unref();
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
