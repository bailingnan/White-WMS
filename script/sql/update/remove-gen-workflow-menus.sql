-- ============================================================
-- Remove legacy code-generation and workflow menu records.
-- Target: MySQL / MariaDB
-- Run once against the existing application database after deployment.
-- Back up sys_menu and sys_role_menu before execution.
-- This migration removes menu definitions and role-menu grants only;
-- it intentionally preserves historical workflow business data.
-- ============================================================

START TRANSACTION;

-- Remove role grants first to avoid orphaned permission mappings.
DELETE srm
FROM sys_role_menu AS srm
INNER JOIN sys_menu AS sm ON sm.menu_id = srm.menu_id
WHERE
    sm.menu_id IN (
        1761400000000000115,
        1761400000000000116,
        1761400000000001055,
        1761400000000001056,
        1761400000000001057,
        1761400000000001058,
        1761400000000001059,
        1761400000000001060
    )
    OR sm.menu_id BETWEEN 1761400000000011616 AND 1761400000000011903
    OR sm.menu_name IN ('代码生成', '工作流')
    OR sm.perms LIKE 'tool:gen:%'
    OR sm.perms LIKE 'workflow:%'
    OR sm.path = 'workflow'
    OR sm.path LIKE 'workflow/%'
    OR sm.component = 'workflow'
    OR sm.component LIKE 'workflow/%';

-- Remove the corresponding menu records.
DELETE FROM sys_menu
WHERE
    menu_id IN (
        1761400000000000115,
        1761400000000000116,
        1761400000000001055,
        1761400000000001056,
        1761400000000001057,
        1761400000000001058,
        1761400000000001059,
        1761400000000001060
    )
    OR menu_id BETWEEN 1761400000000011616 AND 1761400000000011903
    OR menu_name IN ('代码生成', '工作流')
    OR perms LIKE 'tool:gen:%'
    OR perms LIKE 'workflow:%'
    OR path = 'workflow'
    OR path LIKE 'workflow/%'
    OR component = 'workflow'
    OR component LIKE 'workflow/%';

COMMIT;

-- Verify that no code-generation or workflow menu entries remain.
SELECT menu_id, menu_name, path, component, perms
FROM sys_menu
WHERE
    menu_name IN ('代码生成', '工作流')
    OR perms LIKE 'tool:gen:%'
    OR perms LIKE 'workflow:%'
    OR path = 'workflow'
    OR path LIKE 'workflow/%'
    OR component = 'workflow'
    OR component LIKE 'workflow/%';
