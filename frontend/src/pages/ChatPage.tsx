import { ArrowUp, Paperclip } from 'lucide-react'

const prompts = [
  'What should we focus on today?',
  'Review our highest-value opportunity',
  'What needs human approval?',
  'Show opportunities needing investigation',
]

export default function ChatPage() {
  return (
    <div className="chat-page">
      <div className="chat-welcome">
        <div className="commander-mark">C</div>

        <h1>How can I help?</h1>

        <p>
          Ask about opportunities, buyers, tenders, pipeline, risks or the next
          commercial action.
        </p>

        <div className="prompt-grid">
          {prompts.map((prompt) => (
            <button key={prompt} className="prompt-card">
              {prompt}
            </button>
          ))}
        </div>
      </div>

      <div className="composer-area">
        <div className="composer">
          <button className="composer-tool" aria-label="Attach">
            <Paperclip size={18} />
          </button>

          <textarea
            rows={1}
            placeholder="Message Commander..."
            aria-label="Message Commander"
          />

          <button className="composer-send" aria-label="Send">
            <ArrowUp size={18} strokeWidth={2.2} />
          </button>
        </div>

        <div className="composer-caption">
          AI recommendations are evidence-led. Human approval remains required
          for commercial actions.
        </div>
      </div>
    </div>
  )
}
