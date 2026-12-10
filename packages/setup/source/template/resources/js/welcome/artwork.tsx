import { useId } from 'react';

const STAGES = ['route', 'middleware', 'handler', 'response'];

/** A request travelling through the pipeline, drawn on a big D. */
export function DArtwork() {
    const id = useId();
    const sky = `${id}-sky`;
    const glow = `${id}-glow`;

    return (
        <svg
            className="absolute inset-0 h-full w-full"
            viewBox="0 0 400 440"
            preserveAspectRatio="xMidYMid slice"
            role="img"
            aria-label="A request passing through route, middleware, handler and response"
        >
            <defs>
                <linearGradient id={sky} x1="0" y1="0" x2="1" y2="1">
                    <stop offset="0" stopColor="#2b0d0a" />
                    <stop offset="1" stopColor="#120807" />
                </linearGradient>
                <radialGradient id={glow} cx="0.3" cy="0.35" r="0.8">
                    <stop offset="0" stopColor="#F53003" stopOpacity="0.55" />
                    <stop offset="1" stopColor="#F53003" stopOpacity="0" />
                </radialGradient>
            </defs>

            <rect width="400" height="440" fill={`url(#${sky})`} />
            <rect width="400" height="440" fill={`url(#${glow})`} />

            {/* The D: a straight spine and a bowl. */}
            <path
                d="M120 90 H210 C290 90 340 140 340 220 C340 300 290 350 210 350 H120 Z"
                fill="none"
                stroke="#F53003"
                strokeWidth="14"
                strokeLinejoin="round"
                opacity="0.9"
            />
            <path
                d="M120 90 H210 C290 90 340 140 340 220 C340 300 290 350 210 350 H120 Z"
                fill="none"
                stroke="#fff"
                strokeWidth="1.5"
                strokeLinejoin="round"
                opacity="0.35"
                transform="translate(-10 -10)"
            />

            {/* The pipeline. */}
            <g fontFamily="ui-monospace, SFMono-Regular, Menlo, monospace" fontSize="13">
                {STAGES.map((stage, index) => {
                    const y = 128 + index * 58;
                    return (
                        <g key={stage}>
                            {index > 0 && (
                                <line
                                    x1="200"
                                    y1={y - 30}
                                    x2="200"
                                    y2={y - 2}
                                    stroke="#fff"
                                    strokeOpacity="0.35"
                                    strokeDasharray="3 4"
                                />
                            )}
                            <rect
                                x="140"
                                y={y}
                                width="120"
                                height="30"
                                rx="6"
                                fill="#120807"
                                stroke="#fff"
                                strokeOpacity="0.5"
                            />
                            <text x="200" y={y + 20} textAnchor="middle" fill="#fff">
                                {stage}
                            </text>
                        </g>
                    );
                })}
            </g>

            <circle cx="200" cy="108" r="6" fill="#fff">
                <animate attributeName="cy" values="108;340;108" dur="6s" repeatCount="indefinite" />
            </circle>
        </svg>
    );
}
