classdef ExperimentPresenter
    % EXPERIMENTPRESENTER Maps experiment outcomes to UI values.

    methods

        function viewModel = presentWorkspaceTables(obj, experiments)

            viewModel = openmebius.presentation.experiment ...
                .ExperimentWorkspaceViewModel( ...
                InformationTable = ...
                obj.presentInformationTable(experiments), ...
                TracerTable = ...
                obj.presentTracerTable(experiments), ...
                UptakeTable = ...
                obj.presentUptakeTable(experiments));

        end % presentWorkspaceTables

        function viewModel = presentInformationTable(~, experiments)

            viewModel = openmebius.presentation.WorkspaceTableViewModel( ...
                Data = getInfoTable(experiments), ...
                ColumnEditable = true);

        end % presentInformationTable

        function viewModel = presentTracerTable( ...
                ~, experiments, options)

            arguments
                ~
                experiments
                options.ColumnEditable logical = false
            end

            viewModel = openmebius.presentation.WorkspaceTableViewModel( ...
                Data = experiments.getTracerTable(), ...
                ColumnEditable = options.ColumnEditable);

        end % presentTracerTable

        function viewModel = presentUptakeTable(~, experiments)

            viewModel = openmebius.presentation.WorkspaceTableViewModel( ...
                Data = experiments.getUptakeTable(), ...
                ColumnEditable = true);

        end % presentUptakeTable

        function viewModel = presentCalculationStarted(~)

            viewModel = openmebius.presentation.experiment ...
                .ExperimentCalculationViewModel( ...
                SectionStatus = "running");

        end % presentCalculationStarted

        function viewModel = presentCalculationOutcome(~, outcome)

            arguments
                ~
                outcome (1, 1) openmebius.application.experiment ...
                    .ExperimentCalculationOutcome
            end

            if outcome.isSuccess()
                notifications = openmebius.presentation.experiment ...
                    .ExperimentPresenter.successNotifications( ...
                    outcome.Result);
                sectionStatus = "finished";
            else
                message = outcome.ErrorMessage;

                if message == ""
                    message = "MDV calculation failed.";
                end

                notifications = { ...
                    openmebius.presentation.notification ...
                    .Notification.error( ...
                    message, ...
                    Title = "MDV calculation failed", ...
                    ShowAlert = true)};
                sectionStatus = "error";
            end

            viewModel = openmebius.presentation.experiment ...
                .ExperimentCalculationViewModel( ...
                SectionStatus = sectionStatus, ...
                Notifications = notifications);

        end % presentCalculationOutcome

        function viewModel = presentImportStarted(~)

            viewModel = openmebius.presentation.experiment ...
                .ExperimentImportViewModel( ...
                SectionStatus = "running");

        end % presentImportStarted

        function viewModel = presentFileImportCanceled(~)

            viewModel = openmebius.presentation.experiment ...
                .ExperimentImportViewModel();

        end % presentFileImportCanceled

        function viewModel = presentFileImportOutcome(obj, outcome)

            viewModel = obj.presentImportOutcome( ...
                outcome, ...
                "Experiment files", ...
                "Experiment import failed");

        end % presentFileImportOutcome

        function viewModel = presentReloadOutcome(obj, outcome)

            viewModel = obj.presentImportOutcome( ...
                outcome, ...
                "", ...
                "Experiment reload failed");

        end % presentReloadOutcome

        function viewModel = presentRawMSImportOutcome(obj, outcome)

            viewModel = obj.presentImportOutcome( ...
                outcome, ...
                "Raw MS files", ...
                "Raw MS data import failed");

        end % presentRawMSImportOutcome

        function viewModel = presentEditStarted(~)

            viewModel = openmebius.presentation.experiment ...
                .ExperimentEditViewModel( ...
                SectionStatus = "running");

        end % presentEditStarted

        function viewModel = presentInfoSaveOutcome(obj, outcome)

            viewModel = obj.presentEditOutcome( ...
                outcome, "Experiment save failed", ...
                Summary = "Experiment data saved.");

        end % presentInfoSaveOutcome

        function viewModel = presentTracerSaveOutcome(obj, outcome)

            viewModel = obj.presentEditOutcome( ...
                outcome, "Tracer save failed", ...
                Summary = "Tracer and uptake data saved.");

        end % presentTracerSaveOutcome

        function viewModel = presentTracerCopySelectionRequired(~)

            notification = openmebius.presentation.notification ...
                .Notification.warning( ...
                "Select a tracer to copy.");
            viewModel = openmebius.presentation.experiment ...
                .ExperimentEditViewModel( ...
                Notifications = {notification});

        end % presentTracerCopySelectionRequired

        function viewModel = presentTracerCopyOutcome(obj, outcome)

            viewModel = obj.presentEditOutcome( ...
                outcome, ...
                "Tracer copy failed", ...
                SuccessStatus = "", ...
                ErrorStatus = "", ...
                IncludeUpdatedTable = true);

        end % presentTracerCopyOutcome

        function viewModel = presentTracerConfigurationLoadOutcome( ...
                obj, outcome)

            viewModel = obj.presentTracerConfigurationOutcome( ...
                outcome, "Tracer configuration load failed");

        end % presentTracerConfigurationLoadOutcome

        function viewModel = ...
                presentTracerConfigurationPreparationOutcome( ...
                obj, outcome)

            arguments
                obj
                outcome (1, 1) openmebius.application.experiment ...
                    .ExperimentEditOutcome
            end

            if ~outcome.isSuccess()
                viewModel = obj.presentTracerConfigurationOutcome( ...
                    outcome, "Tracer configuration load failed");
                return
            end

            decision = outcome.Result;

            if ~decision.IsAllowed
                notification = openmebius.presentation.notification ...
                    .Notification.warning(decision.Message);
                viewModel = openmebius.presentation.experiment ...
                    .TracerConfigurationViewModel( ...
                    Notifications = {notification});
                return
            end

            viewModel = openmebius.presentation.experiment ...
                .TracerConfigurationViewModel( ...
                IsSuccessful = true, ...
                Position = decision.Position, ...
                EditorTable = decision.EditorTable);

        end % presentTracerConfigurationPreparationOutcome

        function viewModel = presentTracerConfigurationApplyOutcome( ...
                obj, outcome)

            viewModel = obj.presentTracerConfigurationOutcome( ...
                outcome, "Tracer configuration update failed");

        end % presentTracerConfigurationApplyOutcome

    end % methods

    methods (Access = private)

        function viewModel = presentTracerConfigurationOutcome( ...
                ~, outcome, errorTitle)

            arguments
                ~
                outcome (1, 1) openmebius.application.experiment ...
                    .ExperimentEditOutcome
                errorTitle (1, 1) string
            end

            if outcome.isSuccess()
                result = outcome.Result;
                notifications = openmebius.presentation.notification ...
                    .Notification.details(result.Messages);
                viewModel = openmebius.presentation.experiment ...
                    .TracerConfigurationViewModel( ...
                    IsSuccessful = true, ...
                    Position = result.Position, ...
                    EditorTable = result.EditorTable, ...
                    Pattern = result.Pattern, ...
                    Notifications = notifications);
                return
            end

            message = outcome.ErrorMessage;

            if message == ""
                message = errorTitle + ".";
            end

            notification = openmebius.presentation.notification ...
                .Notification.error( ...
                message, ...
                Title = errorTitle, ...
                ShowAlert = true);
            viewModel = openmebius.presentation.experiment ...
                .TracerConfigurationViewModel( ...
                Notifications = {notification});

        end % presentTracerConfigurationOutcome

        function viewModel = presentImportOutcome( ...
                ~, outcome, fileLabel, errorTitle)

            arguments
                ~
                outcome (1, 1) openmebius.application.experiment ...
                    .ExperimentImportOutcome
                fileLabel (1, 1) string
                errorTitle (1, 1) string
            end

            if outcome.isSuccess()
                notifications = openmebius.presentation.experiment ...
                    .ExperimentPresenter.importNotifications( ...
                    outcome.Result, fileLabel);
                sectionStatus = "finished";
                result = outcome.Result;
            else
                message = outcome.ErrorMessage;

                if message == ""
                    message = errorTitle + ".";
                end

                notifications = { ...
                    openmebius.presentation.notification ...
                    .Notification.error( ...
                    message, ...
                    Title = errorTitle, ...
                    ShowAlert = true)};
                sectionStatus = "error";
                result = [];
            end

            viewModel = openmebius.presentation.experiment ...
                .ExperimentImportViewModel( ...
                SectionStatus = sectionStatus, ...
                Result = result, ...
                Notifications = notifications);

        end % presentImportOutcome

        function viewModel = presentEditOutcome( ...
                ~, outcome, errorTitle, options)

            arguments
                ~
                outcome (1, 1) openmebius.application.experiment ...
                    .ExperimentEditOutcome
                errorTitle (1, 1) string
                options.SuccessStatus (1, 1) string = "finished"
                options.ErrorStatus (1, 1) string = "error"
                options.IncludeUpdatedTable (1, 1) logical = false
                options.Summary (1, 1) string = ""
            end

            updatedTable = table();

            if outcome.isSuccess()
                notifications = openmebius.presentation.notification ...
                    .Notification.details(outcome.Result.Messages);
                if options.Summary ~= ""
                    notifications{end + 1, 1} = openmebius.presentation ...
                        .notification.Notification.summary(options.Summary);
                end
                sectionStatus = options.SuccessStatus;

                if options.IncludeUpdatedTable
                    updatedTable = outcome.Result.UpdatedTable;
                end
            else
                message = outcome.ErrorMessage;

                if message == ""
                    message = errorTitle + ".";
                end

                notifications = { ...
                    openmebius.presentation.notification ...
                    .Notification.error( ...
                    message, ...
                    Title = errorTitle, ...
                    ShowAlert = true)};
                sectionStatus = options.ErrorStatus;
            end

            viewModel = openmebius.presentation.experiment ...
                .ExperimentEditViewModel( ...
                SectionStatus = sectionStatus, ...
                UpdatedTable = updatedTable, ...
                Notifications = notifications);

        end % presentEditOutcome

    end % methods (Access = private)

    methods (Static, Access = private)

        function notifications = successNotifications(result)

            import openmebius.presentation.notification.Notification

            notifications = Notification.details(result.Messages);
            if isempty(result.Warnings)
                summary = Notification.summary("MDV calculated.");
            else
                text = result.Warnings(1);
                if numel(result.Warnings) > 1
                    text = text + " (+" + string(numel(result.Warnings) - 1) + " more)";
                end
                summary = Notification.warning(text);
            end
            notifications{end + 1, 1} = summary;

        end % successNotifications

        function notifications = importNotifications(result, fileLabel)

            import openmebius.presentation.notification.Notification

            notifications = Notification.details(result.Messages);
            if fileLabel == ""
                return
            end

            text = fileLabel + " imported: " + string(numel(result.ImportedFiles));
            if ~isempty(result.SkippedFiles)
                text = text + ", skipped: " + ...
                    string(numel(result.SkippedFiles)) + " (already present).";
            end
            notifications{end + 1, 1} = Notification.summary(text);

        end % importNotifications

    end % methods (Static, Access = private)

end % classdef
