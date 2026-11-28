import React, { useEffect, useState } from 'react';
import { createRoot } from 'react-dom/client';
import './style.css';
const API = 'http://localhost:8000/api';
function App() {
    const [panel, setPanel] = useState('user'), [query, setQuery] = useState(''), [messages, setMessages] = useState([]), [loading, setLoading] = useState(false), [alerts, setAlerts] = useState([]), [inquiries, setInquiries] = useState([]), [error, setError] = useState(''), [pending, setPending] = useState('');
    async function refresh() { try { const [a, b] = await Promise.all([fetch(API + '/admin/notifications'), fetch(API + '/admin/inquiries')]); setAlerts(await a.json()); setInquiries(await b.json()); } catch (e) { setError('Backend not reachable. Start FastAPI at localhost:8000.') } }
    useEffect(() => { if (panel === 'admin') refresh() }, [panel]);
    async function send(e) {
        e.preventDefault();
        if (!query.trim() || loading) return;
        const q = query.trim();
        setMessages(m => [...m, { role: 'user', text: q }]);
        setQuery('');
        setLoading(true);
        setError('');
        try {
            const r = await fetch(API + '/chat', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ query: q, pending: pending || null })
            });
            const data = await r.json();
            if (!r.ok) throw new Error(data.detail || 'Request failed');
            setMessages(m => [...m, { role: 'assistant', text: data.reply }]);
            setPending(data.needs_strength ? data.base_query : '');
        } catch (err) {
            setMessages(m => [...m, { role: 'assistant', text: 'Unable to check inventory right now. Please try again.' }]);
            setError(err.message);
            setPending('');
        } finally {
            setLoading(false);
        }
    }
    async function review(id) { await fetch(`${API}/admin/notifications/${id}`, { method: 'PATCH' }); refresh() }
    return <div className="app">
        <header>
            <div>
                <h1>✚ MediAssist</h1><p>Medicine Availability Assistant</p></div>
            <nav><button className={panel === 'user' ? 'active' : ''} onClick={() => setPanel('user')}>User Panel</button>
                <button className={panel === 'admin' ? 'active' : ''} onClick={() => setPanel('admin')}>Admin Panel {alerts.filter(a => a.status === 'UNREAD').length > 0 && <span className="badge">{alerts.filter(a => a.status === 'UNREAD').length}</span>}</button></nav></header>
        {panel === 'user' ? <main className="chat">
            <div className="intro">
                <div className="disclaimer" role="note">
                    <span className="disclaimer-icon">⚠️</span>
                    <div>
                        <strong>Please note</strong>
                        <p>Enter the full name of the medicine (for example, <b>Paracetamol</b>). If there are multiple strengths, I'll ask you which one you need.</p>
                    </div>
                </div>
                <h2>How can I help?</h2><p>Ask whether a medicine is available at the dispensary.</p></div>

            <div className="messages">{messages.length === 0 && <div className="empty">Try asking: <b>Is Paracetamol 500 mg available?</b></div>}{messages.map((m, i) => <div key={i} className={'message ' + m.role}><span>{m.role === 'user' ? 'You' : 'MediAssist'}</span><p>{m.text}</p></div>)}{loading && <div className="message assistant"><span>MediAssist</span><p>Checking inventory…</p></div>}</div><form onSubmit={send} className="inputbar"><input value={query} onChange={e => setQuery(e.target.value)} placeholder="Ask about a medicine…" /><button disabled={loading || !query.trim()}>Send</button></form><small>Availability is based on the inventory dataset and should be confirmed by dispensary staff.</small></main> : <main className="admin"><div className="stats"><div><span>All inquiries</span><strong>{inquiries.length}</strong></div><div><span>Stock alerts</span><strong>{alerts.length}</strong></div><div><span>Unread alerts</span><strong>{alerts.filter(a => a.status === 'UNREAD').length}</strong></div></div><section><h2>Stock alerts</h2>{alerts.length === 0 ? <p className="empty">No unavailable-medicine alerts yet.</p> : alerts.map(a => <article className="alert" key={a.id}><div><h3>{a.medicine_name}</h3><p>{a.message}</p><small>{new Date(a.created_at).toLocaleString()} · {a.status}</small></div>{a.status === 'UNREAD' && <button onClick={() => review(a.id)}>Mark reviewed</button>}</article>)}</section><section><h2>Recent inquiries</h2>{inquiries.length === 0 ? <p className="empty">No inquiries recorded yet.</p> : <div className="tablewrap"><table><thead><tr><th>Medicine</th><th>Query</th><th>Availability</th><th>Date</th></tr></thead><tbody>{inquiries.map(i => <tr key={i.id}><td>{i.medicine_name}</td><td>{i.user_query}</td><td><span className={'status ' + i.availability.toLowerCase()}>{i.availability}</span></td><td>{new Date(i.created_at).toLocaleString()}</td></tr>)}</tbody></table></div>}</section><button className="refresh" onClick={refresh}>Refresh dashboard</button></main>}{error && <p className="error">{error}</p>}<footer>Demo inventory only · Not medical advice</footer></div>
}
createRoot(document.getElementById('root')).render(<App />);
