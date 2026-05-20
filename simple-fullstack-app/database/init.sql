CREATE TABLE IF NOT EXISTS tasks (
    id SERIAL PRIMARY KEY,
    title VARCHAR(255) NOT NULL,
    description TEXT,
    completed BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Insert some sample data
INSERT INTO tasks (title, description, completed) VALUES
('Learn Docker', 'Study Docker containers and orchestration', false),
('Build Angular app', 'Create a task management frontend', false),
('Setup PostgreSQL', 'Configure database connection', true);