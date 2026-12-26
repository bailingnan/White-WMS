-- 由 MySQL 官方镜像在首次创建数据卷时执行，使用仓库中的全量脚本。
SET NAMES utf8mb4;

CREATE DATABASE `ry-cloud`;
USE `ry-cloud`;
SOURCE /wms/sql/ry-cloud.sql

CREATE DATABASE `ry-job`;
USE `ry-job`;
SOURCE /wms/sql/ry-job.sql

CREATE DATABASE `ry-workflow`;
USE `ry-workflow`;
SOURCE /wms/sql/ry-workflow.sql

CREATE DATABASE `ry-ai`;
USE `ry-ai`;
SOURCE /wms/sql/ry-ai.sql
