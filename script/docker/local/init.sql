-- 由 MySQL 官方镜像在首次创建数据卷时执行，使用仓库中的全量脚本。
SET NAMES utf8mb4;

CREATE DATABASE `ry-cloud`;
USE `ry-cloud`;
SOURCE /wms/sql/ry-cloud.sql
SOURCE /wms/sql/seata-at.sql

CREATE DATABASE `ry-job`;
USE `ry-job`;
SOURCE /wms/sql/ry-job.sql

CREATE DATABASE `ry-ai`;
USE `ry-ai`;
SOURCE /wms/sql/ry-ai.sql

-- TC 使用独立的 ry-seata 库，脚本可单独用于已有数据卷。
SOURCE /wms/sql/ry-seata.sql
